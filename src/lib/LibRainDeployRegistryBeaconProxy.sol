// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm, VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {IERC5313} from "@openzeppelin-contracts-5.7.0/interfaces/IERC5313.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {ERC1967Utils} from "@openzeppelin-contracts-5.7.0/proxy/ERC1967/ERC1967Utils.sol";
import {ICloneableFactoryV7} from "../interface/ICloneableFactoryV7.sol";
import {LibICloneableFactoryV7} from "./LibICloneableFactoryV7.sol";
import {LibICloneableFactoryV5} from "./LibICloneableFactoryV5.sol";

import {LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {ConfigRegistry} from "rain-deploy-0.1.60/src/concrete/ConfigRegistry.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.60/src/interface/IConfigRegistryV5.sol";

/// @dev The artifact path a registry beacon proxy suite carries.
string constant REGISTRY_BEACON_PROXY_ARTIFACT_PATH = "rain-factory/RegistryBeaconProxy.sol:RegistryBeaconProxy";

string constant REGISTRY_BEACON_PROXY_UNANCHORABLE_REASON = "A RegistryBeaconProxy, deployed by the factory from "
    "rain-factory's generated creation code with the registry, authority and beacon name as its constructor "
    "arguments. Its source is not compiled here, so there is no artifact to anchor it to; the beacon the binding "
    "resolves to, and each implementation it serves, are the anchored contracts.";

/// A registry beacon proxy's beacon, the beacon's expected code hash, the implementation the beacon serves, and the
/// proxy's expected runtime code and code hash on one chain.
struct RegistryBeaconOnNetwork {
    uint256 chainId;
    address beacon;
    bytes32 codeHash;
    bytes32 proxyCodeHash;
    bytes proxyRuntimeCode;
    /// The implementation the beacon serves on this chain, so a local deploy runs the real `initialize(data)`. MUST
    /// be among the suite's dependencies, which carry its runtime code.
    address implementation;
}

/// One contract a repo deploys as a registry beacon proxy.
/// The address commits to the registry, authority and beacon name, not to the beacon they resolve to or the
/// implementation that runs `initialize(data)`. Every beacon the binding resolves to while the proxy is
/// undeployed MUST give the same `initialize(data)` result, or revert.
struct RegistryBeaconProxyDeploy {
    string suite;
    /// The `ICloneableFactoryV7` that deploys the proxy.
    address factory;
    address registry;
    address authority;
    bytes32 beaconName;
    /// The beacon the binding MUST resolve to at broadcast on each chain. Not committed to by the address.
    RegistryBeaconOnNetwork[] beaconPerNetwork;
    bytes data;
    bytes32 salt;
    /// MUST include each network's factory and registry.
    NetworkDependency[] dependencies;
    /// The proxy's runtime code, generated into `src/generated/` and checked by `Git is clean`.
    bytes runtimeCode;
}

/// The factory call a registry beacon proxy suite's `mechanismData` carries.
struct RegistryBeaconProxyParams {
    address factory;
    address registry;
    address authority;
    bytes32 beaconName;
    RegistryBeaconOnNetwork[] beaconPerNetwork;
    bytes data;
    bytes32 salt;
}

/// @title LibRainDeployRegistryBeaconProxy
/// @notice The REGISTRY_BEACON_PROXY mechanism.
library LibRainDeployRegistryBeaconProxy {
    /// Thrown when the factory on a network does not derive the address this package derives.
    /// @param network The network whose factory was read.
    /// @param factory The factory that was asked.
    /// @param expected The address this package derives.
    /// @param predicted The address the factory says it would deploy to.
    error RegistryBeaconProxyFactoryPredictionMismatch(
        string network, address factory, address expected, address predicted
    );

    /// Thrown when the binding on a network does not resolve to the declared beacon.
    /// @param network The network whose registry was read.
    /// @param expected The declared beacon.
    /// @param resolved The beacon the binding resolves to.
    error RegistryBeaconProxyBeaconMismatch(string network, address expected, address resolved);

    /// Thrown when a suite names no beacon for a chain.
    /// @param chainId The chain id.
    error RegistryBeaconProxyNoBeaconOnNetwork(uint256 chainId);

    /// Thrown when a suite lists a chain more than once.
    /// @param chainId The chain id.
    error RegistryBeaconProxyBeaconListedTwice(uint256 chainId);

    /// Thrown when a chain's entry declares a zero proxy code hash or empty proxy runtime code.
    /// @param chainId The chain id.
    error RegistryBeaconProxyCodeNotDeclared(uint256 chainId);

    /// Thrown when an implementation a beacon serves is not among the suite's dependencies with a code hash.
    /// @param implementation The implementation.
    error RegistryBeaconProxyImplementationUndeclared(address implementation);

    /// Thrown when an implementation's runtime code does not hash to its declared code hash.
    /// @param implementation The implementation.
    /// @param expected The declared code hash.
    /// @param actual The hash of the code given.
    error RegistryBeaconProxyImplementationCodeMismatch(address implementation, bytes32 expected, bytes32 actual);

    /// Thrown when a local deploy finds no code at the implementation the current chain's beacon serves.
    /// @param chainId The chain id.
    /// @param implementation The implementation.
    error RegistryBeaconProxyImplementationNotPlaced(uint256 chainId, address implementation);

    /// Thrown when a local deploy finds no code at the current chain's beacon.
    /// @param chainId The chain id.
    /// @param beacon The beacon.
    error RegistryBeaconProxyBeaconNotPlaced(uint256 chainId, address beacon);

    /// Thrown when a chain's proxy runtime code does not hash to its declared proxy code hash.
    /// @param chainId The chain id.
    /// @param declared The declared proxy code hash.
    /// @param actual The hash of the declared proxy runtime code.
    error RegistryBeaconProxyCodeHashIncoherent(uint256 chainId, bytes32 declared, bytes32 actual);

    /// Thrown when a suite's stored runtime code is no chain's declared proxy runtime code.
    /// @param codeHash The hash of the stored runtime code.
    error RegistryBeaconProxyRuntimeCodeOnNoNetwork(bytes32 codeHash);

    /// Thrown when the beacon on a network does not carry its declared code hash.
    /// @param network The network.
    /// @param beacon The beacon.
    /// @param expected The declared code hash.
    /// @param actual The beacon's code hash.
    error RegistryBeaconProxyBeaconCodeHashMismatch(string network, address beacon, bytes32 expected, bytes32 actual);

    /// Thrown when a registry beacon proxy deployed on the fork answers `owner()` with the deploy key.
    /// @param network The network.
    /// @param proxy The proxy.
    error RegistryBeaconProxySeatsDeployKey(string network, address proxy);

    /// Thrown when `registryBeaconProxyRuntimeCode` cannot construct the beacon locally.
    /// @param beacon The beacon address.
    /// @param implementation The implementation it was to serve.
    error RegistryBeaconProxyBeaconConstructionFailed(address beacon, address implementation);

    /// Thrown when `registryBeaconProxyRuntimeCode` cannot deploy the proxy locally.
    /// @param registry The registry.
    /// @param authority The authority.
    /// @param beaconName The beacon's name.
    error RegistryBeaconProxyLocalDeployFailed(address registry, address authority, bytes32 beaconName);

    /// Thrown when `registryBeaconProxyRuntimeCode` cannot revert the local state it wrote.
    /// @param state The state snapshot.
    error RegistryBeaconProxyLocalStateNotReverted(uint256 state);

    /// @param params The proxy's factory call.
    /// @return Its creation code.
    function registryBeaconProxyCreationCode(RegistryBeaconProxyParams memory params)
        internal
        pure
        returns (bytes memory)
    {
        return LibICloneableFactoryV7.registryBeaconProxyCreationCode(
            params.registry, params.authority, params.beaconName
        );
    }

    /// The proxy's runtime code, for a repo's `script/Build.sol` to generate into `src/generated/`. Etches a
    /// `ConfigRegistry` at `params.registry` binding `beaconName` under `authority` to an `UpgradeableBeacon` at
    /// `chainId`'s beacon serving `chainId`'s implementation, deploys the creation code, then reverts the local state.
    /// @param vm The Vm instance to etch with.
    /// @param params The proxy's factory call.
    /// @param network The network whose beacon to simulate.
    /// @param chainId `network`'s chain id.
    /// @param dependencies The suite's per-network dependencies, holding `network`'s implementation.
    /// @param implementationCode `network`'s implementation's runtime code, hashing to its declared code hash.
    /// @return The proxy's runtime code.
    function registryBeaconProxyRuntimeCodeOnNetwork(
        Vm vm,
        RegistryBeaconProxyParams memory params,
        string memory network,
        uint256 chainId,
        NetworkDependency[] memory dependencies,
        bytes memory implementationCode
    ) internal returns (bytes memory) {
        // The entry's proxy code is what this generates, so it is not validated here.
        RegistryBeaconOnNetwork memory onNetwork = params.beaconPerNetwork[entryIndex(params, chainId)];
        bytes32 codeHash = implementationCodeHash(network, dependencies, onNetwork.implementation);
        if (keccak256(implementationCode) != codeHash) {
            revert RegistryBeaconProxyImplementationCodeMismatch(
                onNetwork.implementation, codeHash, keccak256(implementationCode)
            );
        }
        return
            registryBeaconProxyRuntimeCode(vm, params, onNetwork.beacon, onNetwork.implementation, implementationCode);
    }

    /// @param network The network whose dependencies hold the implementation.
    /// @param dependencies A suite's per-network dependencies.
    /// @param implementation An implementation its beacons serve.
    /// @return The implementation's declared code hash, refusing `RegistryBeaconProxyImplementationUndeclared` unless
    /// `network`'s dependencies hold it with one.
    function implementationCodeHash(
        string memory network,
        NetworkDependency[] memory dependencies,
        address implementation
    ) internal pure returns (bytes32) {
        for (uint256 i = 0; i < dependencies.length; i++) {
            if (
                LibRainDeploy.requiredOn(dependencies[i], network)
                    && dependencies[i].dependency.deployedAddress == implementation
                    && dependencies[i].dependency.codeHash != bytes32(0)
            ) {
                return dependencies[i].dependency.codeHash;
            }
        }
        revert RegistryBeaconProxyImplementationUndeclared(implementation);
    }

    /// @param vm The Vm instance to etch with.
    /// @param params The proxy's factory call.
    /// @param beacon The beacon to simulate.
    /// @param implementation The implementation the beacon serves.
    /// @param implementationCode The implementation's runtime code.
    /// @return The proxy's runtime code.
    function registryBeaconProxyRuntimeCode(
        Vm vm,
        RegistryBeaconProxyParams memory params,
        address beacon,
        address implementation,
        bytes memory implementationCode
    ) internal returns (bytes memory) {
        uint256 state = vm.snapshotState();
        vm.etch(params.registry, address(new ConfigRegistry()).code);
        vm.etch(implementation, implementationCode);
        // slither-disable-next-line too-many-digits
        vm.etch(beacon, bytes.concat(type(UpgradeableBeacon).creationCode, abi.encode(implementation, beacon)));
        // slither-disable-next-line low-level-calls
        (bool constructed, bytes memory beaconCode) = beacon.call("");
        if (!constructed) {
            revert RegistryBeaconProxyBeaconConstructionFailed(beacon, implementation);
        }
        vm.etch(beacon, beaconCode);
        registerBeaconLocally(vm, params, beacon);
        bytes memory creationCode = registryBeaconProxyCreationCode(params);
        address proxy;
        assembly ("memory-safe") {
            proxy := create(0, add(creationCode, 0x20), mload(creationCode))
        }
        if (proxy == address(0)) {
            revert RegistryBeaconProxyLocalDeployFailed(params.registry, params.authority, params.beaconName);
        }
        bytes memory runtimeCode = proxy.code;
        if (!vm.revertToState(state)) {
            revert RegistryBeaconProxyLocalStateNotReverted(state);
        }
        return runtimeCode;
    }

    /// Binds `beaconName` under `authority` in `params.registry` to `beacon`, as the registry holds it on chain.
    /// @param vm The Vm instance to warp and prank with.
    /// @param params The proxy's factory call.
    /// @param beacon The beacon the binding resolves to.
    function registerBeaconLocally(Vm vm, RegistryBeaconProxyParams memory params, address beacon) internal {
        uint256 moment = vm.getBlockTimestamp();
        // slither-disable-next-line unused-return
        try IConfigRegistryV5(params.registry).getV5(params.authority, params.beaconName) returns (
            bytes memory, uint256 registeredAt, bytes32
        ) {
            if (registeredAt > moment) {
                moment = registeredAt;
            }
        } catch {}
        vm.warp(moment + 1);
        (VmSafe.CallerMode mode, address sender, address origin) = vm.readCallers();
        vm.startPrank(params.authority, origin);
        IConfigRegistryV5(params.registry)
            .registerV5(params.authority, params.beaconName, "address", abi.encode(beacon), "");
        vm.stopPrank();
        if (mode == VmSafe.CallerMode.RecurrentPrank) {
            vm.startPrank(sender, origin);
        }
    }

    /// Upgrades `beacon` as its owner to serve `implementation`, as the network's entry declares it does.
    /// @param vm The Vm instance to prank with.
    /// @param beacon The beacon.
    /// @param implementation The implementation it serves.
    function serveLocally(Vm vm, address beacon, address implementation) internal {
        if (UpgradeableBeacon(beacon).implementation() == implementation) {
            return;
        }
        (VmSafe.CallerMode mode, address sender, address origin) = vm.readCallers();
        vm.startPrank(UpgradeableBeacon(beacon).owner(), origin);
        UpgradeableBeacon(beacon).upgradeTo(implementation);
        vm.stopPrank();
        if (mode == VmSafe.CallerMode.RecurrentPrank) {
            vm.startPrank(sender, origin);
        }
    }

    /// Etches `runtimeCode` at `proxy` and writes `beacon` to its ERC-1967 beacon slot, which a beacon proxy's
    /// constructor writes and its runtime code does not, so the proxy reads as one deployed through its constructor.
    /// @param vm The Vm instance to etch with.
    /// @param proxy The proxy's address.
    /// @param runtimeCode The proxy's runtime code.
    /// @param beacon The beacon the proxy reads.
    function placeProxy(Vm vm, address proxy, bytes memory runtimeCode, address beacon) internal {
        vm.etch(proxy, runtimeCode);
        vm.store(proxy, ERC1967Utils.BEACON_SLOT, bytes32(uint256(uint160(beacon))));
    }

    /// Refuses `RegistryBeaconProxyBeaconMismatch` unless the binding on the current network resolves to the
    /// beacon declared on `chainId`.
    /// @param network The network.
    /// @param chainId The network's chain id.
    /// @param params The proxy's factory call.
    function checkBeacon(string memory network, uint256 chainId, RegistryBeaconProxyParams memory params)
        internal
        view
    {
        RegistryBeaconOnNetwork memory onNetwork = beaconOnNetwork(params, chainId);
        address resolved = LibICloneableFactoryV7.resolveBeacon(params.registry, params.authority, params.beaconName);
        if (resolved != onNetwork.beacon) {
            revert RegistryBeaconProxyBeaconMismatch(network, onNetwork.beacon, resolved);
        }
        if (onNetwork.beacon.codehash != onNetwork.codeHash) {
            revert RegistryBeaconProxyBeaconCodeHashMismatch(
                network, onNetwork.beacon, onNetwork.codeHash, onNetwork.beacon.codehash
            );
        }
    }

    /// @param params The proxy's factory call.
    /// @param chainId The chain id.
    /// @return The one entry of `beaconPerNetwork` for `chainId`, refusing `RegistryBeaconProxyNoBeaconOnNetwork` for
    /// none, `RegistryBeaconProxyBeaconListedTwice` for several, `RegistryBeaconProxyCodeNotDeclared` for a zero proxy
    /// code hash or empty proxy runtime code, `RegistryBeaconProxyCodeHashIncoherent` for proxy runtime code that does
    /// not hash to its hash.
    function beaconOnNetwork(RegistryBeaconProxyParams memory params, uint256 chainId)
        internal
        pure
        returns (RegistryBeaconOnNetwork memory)
    {
        RegistryBeaconOnNetwork memory onNetwork = params.beaconPerNetwork[entryIndex(params, chainId)];
        if (onNetwork.proxyCodeHash == bytes32(0) || onNetwork.proxyRuntimeCode.length == 0) {
            revert RegistryBeaconProxyCodeNotDeclared(chainId);
        }
        bytes32 actual = keccak256(onNetwork.proxyRuntimeCode);
        if (actual != onNetwork.proxyCodeHash) {
            revert RegistryBeaconProxyCodeHashIncoherent(chainId, onNetwork.proxyCodeHash, actual);
        }
        return onNetwork;
    }

    /// @param params The proxy's factory call.
    /// @param chainId The chain id.
    /// @return `params` with `beaconPerNetwork` narrowed to `chainId`'s one entry.
    function narrowedToNetwork(RegistryBeaconProxyParams memory params, uint256 chainId)
        internal
        pure
        returns (RegistryBeaconProxyParams memory)
    {
        RegistryBeaconOnNetwork[] memory entries = new RegistryBeaconOnNetwork[](1);
        entries[0] = params.beaconPerNetwork[entryIndex(params, chainId)];
        return RegistryBeaconProxyParams({
            factory: params.factory,
            registry: params.registry,
            authority: params.authority,
            beaconName: params.beaconName,
            beaconPerNetwork: entries,
            data: params.data,
            salt: params.salt
        });
    }

    /// @param params The proxy's factory call.
    /// @param chainId The chain id.
    /// @return The index of the one entry of `beaconPerNetwork` for `chainId`, refusing
    /// `RegistryBeaconProxyNoBeaconOnNetwork` for none and `RegistryBeaconProxyBeaconListedTwice` for several.
    function entryIndex(RegistryBeaconProxyParams memory params, uint256 chainId) internal pure returns (uint256) {
        uint256 found = type(uint256).max;
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            if (params.beaconPerNetwork[i].chainId == chainId) {
                if (found != type(uint256).max) {
                    revert RegistryBeaconProxyBeaconListedTwice(chainId);
                }
                found = i;
            }
        }
        if (found == type(uint256).max) {
            revert RegistryBeaconProxyNoBeaconOnNetwork(chainId);
        }
        return found;
    }

    /// Refuses unless every entry of `beaconPerNetwork` passes `beaconOnNetwork` and `runtimeCode` is one entry's
    /// proxy runtime code.
    /// @param params The proxy's factory call.
    /// @param runtimeCode The suite's stored runtime code.
    function checkProxyCode(RegistryBeaconProxyParams memory params, bytes memory runtimeCode) internal pure {
        bytes32 codeHash = keccak256(runtimeCode);
        bool onSomeNetwork = false;
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            if (beaconOnNetwork(params, params.beaconPerNetwork[i].chainId).proxyCodeHash == codeHash) {
                onSomeNetwork = true;
            }
        }
        if (!onSomeNetwork) {
            revert RegistryBeaconProxyRuntimeCodeOnNoNetwork(codeHash);
        }
    }

    /// @param params The proxy's factory call.
    /// @return The address it lands at.
    function registryBeaconProxyDeployedAddress(RegistryBeaconProxyParams memory params)
        internal
        pure
        returns (address)
    {
        return LibICloneableFactoryV7.predictRegistryBeaconProxyAddress(
            params.factory, params.registry, params.authority, params.beaconName, params.data, params.salt
        );
    }

    /// The REGISTRY_BEACON_PROXY mechanism as a `LibRainDeploy.deployStepToNetworks` step.
    /// @param vm The Vm instance to broadcast with.
    /// @param network The network being deployed to.
    /// @param deployer The deployer address to broadcast as.
    /// @param paramsData The `abi.encode`d `RegistryBeaconProxyParams`.
    /// @return The address the factory deployed the proxy to.
    function registryBeaconProxyDeployStep(Vm vm, string memory network, address deployer, bytes memory paramsData)
        internal
        returns (address)
    {
        RegistryBeaconProxyParams memory params = abi.decode(paramsData, (RegistryBeaconProxyParams));

        console2.log(" - Registry Beacon Proxy Factory:", params.factory);
        checkBeacon(network, block.chainid, params);
        address expectedAddress = registryBeaconProxyDeployedAddress(params);
        address factoryPredictedAddress = ICloneableFactoryV7(params.factory)
            .predictRegistryBeaconProxyAddress(
                params.registry, params.authority, params.beaconName, params.data, params.salt
            );
        if (factoryPredictedAddress != expectedAddress) {
            revert RegistryBeaconProxyFactoryPredictionMismatch(
                network, params.factory, expectedAddress, factoryPredictedAddress
            );
        }

        vm.startBroadcast(deployer);
        address proxy = ICloneableFactoryV7(params.factory)
            .registryBeaconProxy(params.registry, params.authority, params.beaconName, params.data, params.salt);
        vm.stopBroadcast();

        // slither-disable-next-line low-level-calls
        (bool answered, bytes memory owner) = proxy.staticcall(abi.encodeCall(IERC5313.owner, ()));
        if (answered && owner.length >= 0x20 && address(uint160(abi.decode(owner, (uint256)))) == deployer) {
            revert RegistryBeaconProxySeatsDeployKey(network, proxy);
        }
        return proxy;
    }

    /// `registryBeaconProxyDeployStep` without the broadcast: has the current chain id's beacon serve its
    /// implementation, binds it in the registry, constructs the proxy from its creation code, then runs
    /// `initialize(data)` as the factory. The beacon and its implementation are dependencies, placed as constructed;
    /// `RegistryBeaconProxyBeaconNotPlaced` and `RegistryBeaconProxyImplementationNotPlaced` refuse an empty one.
    function registryBeaconProxyDeployStepLocally(Vm vm, address, bytes memory paramsData) internal returns (address) {
        RegistryBeaconProxyParams memory params = abi.decode(paramsData, (RegistryBeaconProxyParams));
        RegistryBeaconOnNetwork memory onNetwork = beaconOnNetwork(params, block.chainid);
        address proxy = registryBeaconProxyDeployedAddress(params);
        if (onNetwork.beacon.code.length == 0) {
            revert RegistryBeaconProxyBeaconNotPlaced(block.chainid, onNetwork.beacon);
        }
        if (onNetwork.implementation.code.length == 0) {
            revert RegistryBeaconProxyImplementationNotPlaced(block.chainid, onNetwork.implementation);
        }
        serveLocally(vm, onNetwork.beacon, onNetwork.implementation);
        registerBeaconLocally(vm, params, onNetwork.beacon);
        vm.etch(proxy, registryBeaconProxyCreationCode(params));
        // slither-disable-next-line low-level-calls
        (bool proxyConstructed, bytes memory proxyCode) = proxy.call("");
        if (!proxyConstructed) {
            revert RegistryBeaconProxyLocalDeployFailed(params.registry, params.authority, params.beaconName);
        }
        vm.etch(proxy, proxyCode);
        // Foundry rejects a single prank under the caller's active startPrank, so it is overridden then restored.
        (VmSafe.CallerMode mode, address sender, address origin) = vm.readCallers();
        vm.startPrank(params.factory, origin);
        LibICloneableFactoryV5.initializeChild(proxy, params.data);
        vm.stopPrank();
        if (mode == VmSafe.CallerMode.RecurrentPrank) {
            vm.startPrank(sender, origin);
        }
        return proxy;
    }
}
