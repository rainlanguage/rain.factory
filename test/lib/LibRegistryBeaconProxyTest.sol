// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {ConfigRegistry} from "rain-deploy-0.1.61/src/concrete/ConfigRegistry.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.61/src/interface/IConfigRegistryV5.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {ExternalDeployment} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibExternalDeployments} from "./LibExternalDeployments.sol";
import {TestCloneFactory} from "../../src/test/TestCloneFactory.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyDeploy,
    RegistryBeaconProxyParams
} from "../../src/lib/LibRainDeployRegistryBeaconProxy.sol";

/// @title LibRegistryBeaconProxyTest
/// @notice The registry beacon proxy declarations the tests share.
library LibRegistryBeaconProxyTest {
    address internal constant AUTHORITY =
        address(uint160(uint256(keccak256("rain.factory.test.registry-beacon-proxy.authority"))));
    bytes32 internal constant BEACON_NAME = keccak256("rain.factory.test.registry-beacon-proxy.beacon");
    /// The network `runtimeOnChain` declares its dependencies on; generation does not read the name.
    string internal constant GENERATED_ON = "generated-on";

    /// Binds `BEACON_NAME` under `AUTHORITY` in `registry` to `beacon`.
    /// @param vm The Vm instance to prank with.
    /// @param registry A `ConfigRegistry`.
    /// @param beacon The beacon.
    function bind(Vm vm, address registry, address beacon) internal {
        vm.prank(AUTHORITY);
        IConfigRegistryV5(registry).registerV5(AUTHORITY, BEACON_NAME, "address", abi.encode(beacon), "");
    }

    /// Constructs an `UpgradeableBeacon` serving `implementation`, owned by `owner`, at `beacon`.
    function placeBeacon(Vm vm, address beacon, address implementation, address owner) internal {
        vm.etch(beacon, bytes.concat(type(UpgradeableBeacon).creationCode, abi.encode(implementation, owner)));
        (bool constructed, bytes memory beaconCode) = beacon.call("");
        require(constructed, "beacon construction failed");
        vm.etch(beacon, beaconCode);
    }

    /// A fresh `TestCloneFactory`, `ConfigRegistry` and `UpgradeableBeacon` serving `implementation`, the beacon
    /// bound in the registry and listed for the current chain.
    /// @param vm The Vm instance to prank with.
    /// @param implementation The implementation the beacon serves.
    /// @param beaconOwner The beacon's owner.
    /// @param data The init data.
    /// @param salt The salt.
    /// @return The factory call.
    function live(Vm vm, address implementation, address beaconOwner, bytes memory data, bytes32 salt)
        internal
        returns (RegistryBeaconProxyParams memory)
    {
        address registry = address(new ConfigRegistry());
        address beacon = address(new UpgradeableBeacon(implementation, beaconOwner));
        bind(vm, registry, beacon);
        RegistryBeaconProxyParams memory params = RegistryBeaconProxyParams({
            factory: address(new TestCloneFactory()),
            registry: registry,
            authority: AUTHORITY,
            beaconName: BEACON_NAME,
            beaconPerNetwork: new RegistryBeaconOnNetwork[](0),
            data: data,
            salt: salt
        });
        params.beaconPerNetwork = onlyOn(vm, params, block.chainid, beacon, implementation);
        return params;
    }

    /// `entry` with the runtime code `params`'s proxy has with the name bound to the entry's beacon, simulated with
    /// that beacon serving the entry's implementation, and that code's hash.
    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param entry The entry.
    /// @return `entry` with its proxy code.
    function withProxyCode(Vm vm, RegistryBeaconProxyParams memory params, RegistryBeaconOnNetwork memory entry)
        internal
        returns (RegistryBeaconOnNetwork memory)
    {
        return withProxyCode(vm, params, entry, entry.implementation.code);
    }

    /// `withProxyCode` simulating the entry's implementation with `implementationCode`.
    function withProxyCode(
        Vm vm,
        RegistryBeaconProxyParams memory params,
        RegistryBeaconOnNetwork memory entry,
        bytes memory implementationCode
    ) internal returns (RegistryBeaconOnNetwork memory) {
        bytes memory proxyRuntimeCode =
            LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
                    vm, params, entry.beacon, entry.implementation, implementationCode
                );
        return RegistryBeaconOnNetwork({
            chainId: entry.chainId,
            beacon: entry.beacon,
            codeHash: entry.codeHash,
            proxyCodeHash: keccak256(proxyRuntimeCode),
            proxyRuntimeCode: proxyRuntimeCode,
            implementation: entry.implementation
        });
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainId The chain id.
    /// @param beacon The beacon.
    /// @param implementation The implementation the beacon serves.
    /// @return `beacon` on `chainId`, at the hash of the code it holds now, serving `implementation` with the code it
    /// holds now, with `params`'s proxy code there.
    function onNetwork(
        Vm vm,
        RegistryBeaconProxyParams memory params,
        uint256 chainId,
        address beacon,
        address implementation
    ) internal returns (RegistryBeaconOnNetwork memory) {
        return withProxyCode(
            vm,
            params,
            RegistryBeaconOnNetwork({
                chainId: chainId,
                beacon: beacon,
                codeHash: beacon.codehash,
                proxyCodeHash: bytes32(0),
                proxyRuntimeCode: "",
                implementation: implementation
            })
        );
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainId The chain id.
    /// @param beacon A live beacon.
    /// @return `onNetwork(vm, params, chainId, beacon, implementation)`, `implementation` the one `beacon` serves now.
    function onNetwork(Vm vm, RegistryBeaconProxyParams memory params, uint256 chainId, address beacon)
        internal
        returns (RegistryBeaconOnNetwork memory)
    {
        return onNetwork(vm, params, chainId, beacon, UpgradeableBeacon(beacon).implementation());
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainId The chain id.
    /// @param beacon The beacon.
    /// @param implementation The implementation the beacon serves.
    /// @return `onNetwork(vm, params, chainId, beacon, implementation)` alone.
    function onlyOn(
        Vm vm,
        RegistryBeaconProxyParams memory params,
        uint256 chainId,
        address beacon,
        address implementation
    ) internal returns (RegistryBeaconOnNetwork[] memory) {
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = new RegistryBeaconOnNetwork[](1);
        beaconPerNetwork[0] = onNetwork(vm, params, chainId, beacon, implementation);
        return beaconPerNetwork;
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainId The chain id.
    /// @param beacon A live beacon.
    /// @return `onNetwork(vm, params, chainId, beacon)` alone.
    function onlyOn(Vm vm, RegistryBeaconProxyParams memory params, uint256 chainId, address beacon)
        internal
        returns (RegistryBeaconOnNetwork[] memory)
    {
        return onlyOn(vm, params, chainId, beacon, UpgradeableBeacon(beacon).implementation());
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainIds The chain ids.
    /// @param beacon A live beacon.
    /// @return `params.beaconPerNetwork` then `onNetwork(vm, params, chainId, beacon)` for each of `chainIds`.
    function alsoOn(Vm vm, RegistryBeaconProxyParams memory params, uint256[] memory chainIds, address beacon)
        internal
        returns (RegistryBeaconOnNetwork[] memory)
    {
        uint256 listed = params.beaconPerNetwork.length;
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = new RegistryBeaconOnNetwork[](listed + chainIds.length);
        for (uint256 i = 0; i < listed; i++) {
            beaconPerNetwork[i] = params.beaconPerNetwork[i];
        }
        for (uint256 i = 0; i < chainIds.length; i++) {
            beaconPerNetwork[listed + i] = onNetwork(vm, params, chainIds[i], beacon);
        }
        return beaconPerNetwork;
    }

    /// `params`'s factory, registry and each distinct implementation its beacons serve, with the code they hold now.
    /// @param params The factory call.
    /// @return The deployments.
    function externalDeploymentsOf(RegistryBeaconProxyParams memory params)
        internal
        view
        returns (ExternalDeployment[] memory)
    {
        ExternalDeployment[] memory deployments = new ExternalDeployment[](2 + params.beaconPerNetwork.length);
        deployments[0] = LibExternalDeployments.at(params.factory, params.factory.code);
        deployments[1] = LibExternalDeployments.at(params.registry, params.registry.code);
        uint256 count = 2;
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            address implementation = params.beaconPerNetwork[i].implementation;
            bool seen = false;
            for (uint256 j = 2; j < count; j++) {
                seen = seen || deployments[j].deployedAddress == implementation;
            }
            if (!seen) {
                deployments[count++] = LibExternalDeployments.at(implementation, implementation.code);
            }
        }
        assembly ("memory-safe") {
            mstore(deployments, count)
        }
        return deployments;
    }

    /// `externalDeploymentsOf(params)` as dependencies.
    /// @param params The factory call.
    /// @return The dependencies.
    function dependenciesOf(RegistryBeaconProxyParams memory params) internal view returns (DeployDependency[] memory) {
        return LibExternalDeployments.dependencies(externalDeploymentsOf(params));
    }

    /// `dependenciesOf(params)` on every supported network.
    function networkDependenciesOf(RegistryBeaconProxyParams memory params)
        internal
        view
        returns (NetworkDependency[] memory)
    {
        return LibRainDeploy.onNetworks(dependenciesOf(params), LibRainDeploy.supportedNetworks());
    }

    /// `params` declared, its `networkDependenciesOf` its dependencies.
    /// @param suite The suite key.
    /// @param params The factory call.
    /// @param runtimeCode The proxy's declared runtime code.
    /// @return The declaration.
    function declared(string memory suite, RegistryBeaconProxyParams memory params, bytes memory runtimeCode)
        internal
        view
        returns (RegistryBeaconProxyDeploy memory)
    {
        NetworkDependency[] memory dependencies = networkDependenciesOf(params);
        return RegistryBeaconProxyDeploy({
            suite: suite,
            factory: params.factory,
            registry: params.registry,
            authority: params.authority,
            beaconName: params.beaconName,
            beaconPerNetwork: params.beaconPerNetwork,
            data: params.data,
            salt: params.salt,
            dependencies: dependencies,
            runtimeCode: runtimeCode
        });
    }

    /// The generated runtime code of `params`'s proxy on the chain of `params.beaconPerNetwork[0]`.
    /// @param vm The Vm instance to generate with.
    /// @param params The factory call.
    /// @return The proxy's runtime code.
    function runtimeOf(Vm vm, RegistryBeaconProxyParams memory params) internal returns (bytes memory) {
        return runtimeOnChain(vm, params, dependenciesOf(params), params.beaconPerNetwork[0].chainId);
    }

    /// `params`'s proxy code on `chainId`, `dependencies` declared on the one network it is generated for, the
    /// implementation's code read from where it is deployed now.
    function runtimeOnChain(
        Vm vm,
        RegistryBeaconProxyParams memory params,
        DeployDependency[] memory dependencies,
        uint256 chainId
    ) internal returns (bytes memory) {
        string[] memory networks = new string[](1);
        networks[0] = GENERATED_ON;
        address implementation =
            params.beaconPerNetwork[LibRainDeployRegistryBeaconProxy.entryIndex(params, chainId)].implementation;
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCodeOnNetwork(
            vm, params, GENERATED_ON, chainId, LibRainDeploy.onNetworks(dependencies, networks), implementation.code
        );
    }
}
