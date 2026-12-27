// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {StdConstants} from "forge-std-1.17.0/src/StdConstants.sol";
import {ICloneableFactoryV6} from "../interface/deprecated/ICloneableFactoryV6.sol";

import {
    DeployDeclaration,
    DeployMechanismHandler,
    DeploySuite
} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";
import {ChainDeploy, LibRainDeployExtendedNetworks} from "./LibRainDeployExtendedNetworks.sol";
import {ChainBeacon} from "./LibRainDeployBeacon.sol";
import {LibRainDeploySnapshot} from "rain-deploy-0.1.62/src/lib/LibRainDeploySnapshot.sol";
import {LibLazyBytes} from "rain-deploy-0.1.62/src/lib/LibLazyBytes.sol";
import {LibDeploySuiteCopy} from "rain-deploy-0.1.62/src/lib/LibDeploySuiteCopy.sol";
import {LibRainDeployMemory} from "rain-deploy-0.1.62/src/lib/LibRainDeployMemory.sol";
import {
    CLONE_ARTIFACT_PATH,
    CloneDeploy,
    CloneNetworks,
    CloneParams,
    LibRainDeployClone
} from "./LibRainDeployClone.sol";
import {BEACON_PROXY_ARTIFACT_PATH, BeaconProxyDeploy, LibRainDeployBeaconProxy} from "./LibRainDeployBeaconProxy.sol";
import {
    REGISTRY_BEACON_PROXY_ARTIFACT_PATH,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyDeploy,
    RegistryBeaconProxyParams,
    LibRainDeployRegistryBeaconProxy
} from "./LibRainDeployRegistryBeaconProxy.sol";
import {LibRainDeployCloneSnapshot} from "./LibRainDeployCloneSnapshot.sol";
import {LibRainDeployCloneOnChainChecks} from "./LibRainDeployCloneOnChainChecks.sol";
import {LibRainDeployBeaconDeclarationChecks} from "./LibRainDeployBeaconDeclarationChecks.sol";
import {LibRainDeployBeaconResolution, ResolvedBeacon} from "./LibRainDeployBeaconResolution.sol";

/// The extended networks one per-network release declares beyond its record.
struct ExtendedNetworksDeclaration {
    /// The release's suite key.
    string suite;
    /// The networks, each with its own data and address.
    ChainDeploy[] networks;
}

/// The config every clone handler carries.
struct CloneLayerConfig {
    /// The beacons beacon proxy suites resolve through.
    ChainBeacon[] beacons;
    /// The root extended networks records are read and written under.
    string extendedNetworksRoot;
    /// Each per-network release's extended networks.
    ExtendedNetworksDeclaration[] extended;
    /// The root a generated lib reaches this package's `src/` by; `extend` derives it from `foundry.toml`.
    string factoryImportRoot;
    /// The beacons `checkNetworks` resolved on the networks checked, for `checkNetwork`.
    ResolvedBeacon[] resolvedBeacons;
}

/// @dev Tags an EIP-1167 clone suite's `mechanismData`: `abi.encode(CLONE_MECHANISM, abi.encode(CloneParams))`.
bytes32 constant CLONE_MECHANISM = keccak256("rain.factory.deploy.mechanism.clone");

/// @dev Tags a per-network clone suite's `mechanismData`: `abi.encode(CLONE_PER_NETWORK_MECHANISM,
/// abi.encode(CloneNetworks))`.
bytes32 constant CLONE_PER_NETWORK_MECHANISM = keccak256("rain.factory.deploy.mechanism.clone-per-network");

/// @dev Tags a beacon proxy suite's `mechanismData`: `abi.encode(BEACON_PROXY_MECHANISM, abi.encode(CloneParams))`,
/// the params' `implementation` holding the beacon.
bytes32 constant BEACON_PROXY_MECHANISM = keccak256("rain.factory.deploy.mechanism.beacon-proxy");

/// @dev Tags a per-network beacon proxy suite's `mechanismData`: `abi.encode(BEACON_PROXY_PER_NETWORK_MECHANISM,
/// abi.encode(CloneNetworks))`.
bytes32 constant BEACON_PROXY_PER_NETWORK_MECHANISM =
    keccak256("rain.factory.deploy.mechanism.beacon-proxy-per-network");

/// @dev Tags a registry beacon proxy suite's `mechanismData`: `abi.encode(REGISTRY_BEACON_PROXY_MECHANISM,
/// abi.encode(RegistryBeaconProxyParams))`.
bytes32 constant REGISTRY_BEACON_PROXY_MECHANISM = keccak256("rain.factory.deploy.mechanism.registry-beacon-proxy");

/// Thrown when a clone suite's declared factory, run locally, puts the clone somewhere other than
/// the address the factory formula derives.
/// @param suite The suite being derived.
/// @param formulaAddress The address `paramsAddress` computed: `LibRainDeployClone.cloneDeployedAddress` for a clone,
/// `LibRainDeployBeaconProxy.beaconProxyDeployedAddress` for a beacon proxy.
/// @param factoryAddress The address the declared factory actually deployed to.
error CloneDerivationMismatch(string suite, address formulaAddress, address factoryAddress);

/// Thrown when extended networks are declared for a suite that is not per network.
/// @param suite The suite.
error ExtendedNetworksUnexpected(string suite);

/// Thrown when a clone suite's `creationCode` is not the EIP-1167 creation code for the implementation its
/// `mechanismData` names, or a beacon proxy suite's is not the `BeaconProxy` creation code over its beacon.
/// @param suite The suite being derived.
error CloneCreationCodeMismatch(string suite);

/// Thrown when a per-network clone or beacon proxy suite carries a `storedDeployedAddress`.
/// @param suite The suite carrying the address.
/// @param storedDeployedAddress The address it carries.
error UnexpectedStoredDeployedAddress(string suite, address storedDeployedAddress);

/// Thrown when a clone or beacon proxy declaration sets `initDataPerNetwork` and also declares `data` for every
/// network.
/// @param suite The declaration's suite key.
error CloneDataAmbiguous(string suite);

/// Thrown when an extended network's address is not the one its init data derives under the release.
/// @param suite The release's suite key.
/// @param chainId The extended network's chain id.
/// @param derivedAddress The address its init data derives.
/// @param extendedAddress The address it declares.
error ExtendedNetworkAddressMismatch(string suite, uint256 chainId, address derivedAddress, address extendedAddress);

/// Thrown when a per-network release is checked on, or about to be broadcast to, a network it neither records nor
/// declares as extended, whether or not anything is live at the address its declared init data derives there.
/// At broadcast that address is what the declared data derives now, not necessarily where the release is live: a
/// release already broadcast there is declared with the init data it was broadcast with, from its `NewClone` event.
/// @param suite The release's suite key.
/// @param network The network.
/// @param deployedAddress The address checked or to be broadcast there.
error ExtendedNetworkUnfrozen(string suite, string network, address deployedAddress);

/// Thrown when the snapshot a shared network's local deploy runs in fails to restore.
/// @param suite The suite deployed.
/// @param snapshotId The snapshot that failed to restore.
error CloneSnapshotRevertFailed(string suite, uint256 snapshotId);

/// @title LibRainDeployCloneMechanism
/// @notice The clone and beacon proxy mechanisms over a suite whose `mechanismData` carries one of their ids.
library LibRainDeployCloneMechanism {
    /// The `CLONE_MECHANISM` handler, carrying the layer config and every declaration-wide step: the declaration and
    /// network checks and the legacy record claim for all four ids.
    /// @return The handler, config the default `CloneLayerConfig`.
    function handler() internal view returns (DeployMechanismHandler memory) {
        DeployMechanismHandler memory h = idHandler(CLONE_MECHANISM);
        h.config = abi.encode(
            CloneLayerConfig({
                beacons: new ChainBeacon[](0),
                extendedNetworksRoot: LibRainDeploySnapshot.LIB_FS_ROOT,
                extended: new ExtendedNetworksDeclaration[](0),
                factoryImportRoot: LibRainDeployCloneSnapshot.factoryImportRootForToml(
                    StdConstants.VM, StdConstants.VM.readFile("foundry.toml")
                ),
                resolvedBeacons: new ResolvedBeacon[](0)
            })
        );
        h.checkDeclaration = checkDeclaration;
        h.checkNetwork = LibRainDeployBeaconResolution.checkNetwork;
        h.legacyRecordId = LibRainDeployCloneSnapshot.legacyRecordId;
        h.checkNetworks = LibRainDeployBeaconResolution.checkNetworks;
        return h;
    }

    /// The suite steps every id shares, with no config, no declaration-wide step and no legacy record claim.
    /// @param id The mechanism id.
    /// @return The handler.
    function idHandler(bytes32 id) private pure returns (DeployMechanismHandler memory) {
        return DeployMechanismHandler({
            id: id,
            config: "",
            deployedAddress: deployedAddress,
            recordedAddress: recordedAddress,
            deployStepData: deployStepData,
            references: references,
            deployStep: deployStep,
            deployStepLocally: deployStepLocally,
            deployLocally: deployLocallyOnNetwork,
            deployLocallyOnChain: deployLocallyOnChain,
            placeForDeployStep: placeForDeployStep,
            addRecordedNetworks: addRecordedNetworks,
            checkNetworkFrozen: checkNetworkFrozen,
            checkOnChain: LibRainDeployCloneOnChainChecks.checkOnChain,
            checkBroadcastSeat: LibRainDeployCloneOnChainChecks.checkBroadcastSeat,
            checkDeclaration: noDeclarationCheck,
            checkNetwork: noNetworkCheck,
            logVerification: logVerification,
            writeSuiteSnapshot: LibRainDeployCloneSnapshot.writeSuiteSnapshot,
            releasedMechanismData: LibRainDeployCloneSnapshot.releasedMechanismData,
            releasedImport: id == CLONE_MECHANISM
                ? LibRainDeployCloneSnapshot.releasedCloneImport
                : id == CLONE_PER_NETWORK_MECHANISM
                    ? LibRainDeployCloneSnapshot.releasedClonePerNetworkImport
                    : id == BEACON_PROXY_MECHANISM
                        ? LibRainDeployCloneSnapshot.releasedBeaconProxyImport
                        : id == REGISTRY_BEACON_PROXY_MECHANISM
                            ? LibRainDeployCloneSnapshot.releasedRegistryBeaconProxyImport
                            : LibRainDeployCloneSnapshot.releasedBeaconProxyPerNetworkImport,
            legacyRecordId: noLegacyRecord,
            checkNetworks: noNetworksCheck
        });
    }

    /// Appends `handler()` and the `CLONE_PER_NETWORK_MECHANISM`, `BEACON_PROXY_MECHANISM`,
    /// `BEACON_PROXY_PER_NETWORK_MECHANISM` and `REGISTRY_BEACON_PROXY_MECHANISM` handlers to `d`.
    /// @param d The declaration, mutated.
    function extend(DeployDeclaration memory d) internal view {
        LibRainDeployDeclaration.addMechanism(d, handler());
        LibRainDeployDeclaration.addMechanism(d, idHandler(CLONE_PER_NETWORK_MECHANISM));
        LibRainDeployDeclaration.addMechanism(d, idHandler(BEACON_PROXY_MECHANISM));
        LibRainDeployDeclaration.addMechanism(d, idHandler(BEACON_PROXY_PER_NETWORK_MECHANISM));
        LibRainDeployDeclaration.addMechanism(d, idHandler(REGISTRY_BEACON_PROXY_MECHANISM));
    }

    /// @param d The declaration, extended.
    /// @return The layer config the `CLONE_MECHANISM` handler carries, decoded.
    function layerConfig(DeployDeclaration memory d) internal pure returns (CloneLayerConfig memory) {
        return abi.decode(
            d.mechanisms[LibRainDeployDeclaration.mechanismIndexById(d, CLONE_MECHANISM, "")].config, (CloneLayerConfig)
        );
    }

    /// Replaces the layer config the `CLONE_MECHANISM` handler carries.
    /// @param d The declaration, extended, mutated.
    /// @param config The config.
    function setLayerConfig(DeployDeclaration memory d, CloneLayerConfig memory config) private pure {
        for (uint256 i = 0; i < d.mechanisms.length; i++) {
            if (d.mechanisms[i].id == CLONE_MECHANISM) {
                d.mechanisms[i].config = abi.encode(config);
            }
        }
    }

    /// @param d The declaration, extended, mutated.
    /// @param beacons The beacons beacon proxy suites resolve through.
    function setBeacons(DeployDeclaration memory d, ChainBeacon[] memory beacons) internal pure {
        CloneLayerConfig memory config = layerConfig(d);
        config.beacons = beacons;
        setLayerConfig(d, config);
    }

    /// @param d The declaration, extended, mutated.
    /// @param resolved The beacons resolved on the networks checked.
    function setResolvedBeacons(DeployDeclaration memory d, ResolvedBeacon[] memory resolved) internal pure {
        CloneLayerConfig memory config = layerConfig(d);
        config.resolvedBeacons = resolved;
        setLayerConfig(d, config);
    }

    /// @param d The declaration, extended, mutated.
    /// @param root The root extended networks records are read and written under.
    function setExtendedNetworksRoot(DeployDeclaration memory d, string memory root) internal pure {
        CloneLayerConfig memory config = layerConfig(d);
        config.extendedNetworksRoot = root;
        setLayerConfig(d, config);
    }

    /// @param d The declaration, extended, mutated.
    /// @param extended Each per-network release's extended networks.
    function setExtendedNetworks(DeployDeclaration memory d, ExtendedNetworksDeclaration[] memory extended)
        internal
        pure
    {
        CloneLayerConfig memory config = layerConfig(d);
        config.extended = extended;
        setLayerConfig(d, config);
    }

    /// @param d The declaration, extended, mutated.
    /// @param root The root a generated lib reaches this package's `src/` by, in place of the one `foundry.toml` gives.
    function setFactoryImportRoot(DeployDeclaration memory d, string memory root) internal pure {
        CloneLayerConfig memory config = layerConfig(d);
        config.factoryImportRoot = root;
        setLayerConfig(d, config);
    }

    /// The layer's `checkDeclaration`: the declared beacons, the declared extended networks and every suite's
    /// dependencies on its networks.
    /// @param d The declaration.
    function checkDeclaration(DeployDeclaration memory d) internal {
        LibRainDeployBeaconDeclarationChecks.checkDeclaration(d);
        LibRainDeployCloneOnChainChecks.checkDeclarationPerNetwork(d);
        LibRainDeployCloneOnChainChecks.checkDeclarationDependencies(d);
    }

    function noDeclarationCheck(DeployDeclaration memory) internal pure {}

    function noNetworkCheck(DeployDeclaration memory, string memory, uint256) internal pure {}

    function noLegacyRecord(DeployDeclaration memory, Vm, string memory) internal pure returns (bytes32) {
        return 0;
    }

    function noNetworksCheck(DeployDeclaration memory, SupportedNetwork[] memory)
        internal
        pure
        returns (uint256[] memory)
    {
        return new uint256[](0);
    }

    /// The extended networks `config` declares for `suite`, or none.
    /// @param config The layer config.
    /// @param suite The release's suite key.
    /// @return The networks.
    function extendedNetworksOf(CloneLayerConfig memory config, string memory suite)
        internal
        pure
        returns (ChainDeploy[] memory)
    {
        for (uint256 i = 0; i < config.extended.length; i++) {
            if (keccak256(bytes(config.extended[i].suite)) == keccak256(bytes(suite))) {
                return config.extended[i].networks;
            }
        }
        return new ChainDeploy[](0);
    }

    /// Deploys the suite's clone, beacon proxy or registry beacon proxy on every network in play under its own chain
    /// id, one sharing an earlier network's address in a reverted snapshot, so a refusal on any network refuses.
    /// @return The suite's address on each of its `networks`, positionally: a one-data suite's one address repeated, a
    /// per-network suite's own clone there, or zero on a network it records no clone on. Every address is left
    /// deployed, once, under the chain id of its first network.
    function deployLocally(DeployDeclaration memory d, DeploySuiteIndex memory index, Vm vm, DeploySuite memory suite)
        internal
        returns (address[] memory)
    {
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(suite.networks);
        uint256[] memory chainIds = LibRainDeploy.networkChainIds(configs);
        address[] memory deployed = new address[](chainIds.length);
        bool[] memory inPlay = new bool[](chainIds.length);
        // Empty for a one-data suite, which derives on every network.
        uint256[] memory recorded = addressChainIds(suite);
        uint256 callerChainId = block.chainid;
        for (uint256 i = 0; i < chainIds.length; i++) {
            // The matrix refuses an unrecorded network in play before deriving, so one here is out of play.
            inPlay[i] = recorded.length == 0 || contains(recorded, chainIds[i]);
            if (inPlay[i]) {
                deployed[i] = deployedAddress(d, suite, chainIds[i]);
            }
        }
        // Before any address is left deployed, so a shared network deploys onto a fresh address as its broadcast does.
        for (uint256 i = 0; i < chainIds.length; i++) {
            if (inPlay[i] && deployedEarlier(deployed, inPlay, i)) {
                uint256 snapshotId = vm.snapshotState();
                vm.chainId(chainIds[i]);
                deployOnNetwork(
                    LocalDeployContext({d: d, index: index, vm: vm, network: configs[i].name}),
                    suite,
                    chainIds[i],
                    deployed[i]
                );
                if (!vm.revertToStateAndDelete(snapshotId)) {
                    revert CloneSnapshotRevertFailed(suite.suite, snapshotId);
                }
            }
        }
        for (uint256 i = 0; i < chainIds.length; i++) {
            if (inPlay[i] && !deployedEarlier(deployed, inPlay, i)) {
                vm.chainId(chainIds[i]);
                deployOnNetwork(
                    LocalDeployContext({d: d, index: index, vm: vm, network: configs[i].name}),
                    suite,
                    chainIds[i],
                    deployed[i]
                );
            }
        }
        vm.chainId(callerChainId);
        return deployed;
    }

    /// Places the suite's dependency closure on every network in play, under its chain id, and leaves it placed. A
    /// caller writing many snapshots calls it before each `writeSuiteSnapshot`, which reverts its own deploys, so a
    /// dependency shared by many suites is deployed once rather than once per suite and network.
    function placeDependencyClosures(
        DeployDeclaration memory d,
        DeploySuiteIndex memory index,
        Vm vm,
        DeploySuite memory suite
    ) internal {
        LibRainDeployDeclaration.buildIndex(d, index);
        uint256 start = LibRainDeployMemory.freeMemoryPointer();
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(suite.networks);
        uint256[] memory recorded = addressChainIds(suite);
        uint256 callerChainId = block.chainid;
        uint256 mark = LibRainDeployMemory.freeMemoryPointer();
        for (uint256 i = 0; i < configs.length; i++) {
            if (recorded.length == 0 || contains(recorded, configs[i].chainId)) {
                address[] memory own = new address[](1);
                own[0] = deployedAddress(d, suite, configs[i].chainId);
                vm.chainId(configs[i].chainId);
                LibRainDeployDeclaration.etchDependencyClosure(
                    LocalDeployContext({d: d, index: index, vm: vm, network: configs[i].name}), suite, own
                );
            }
            LibRainDeployMemory.reclaim(mark);
        }
        vm.chainId(callerChainId);
        LibRainDeployMemory.reclaim(start);
    }

    /// Etches `ctx.network`'s dependency closure and deploys the suite's `deployed` address there.
    function deployOnNetwork(LocalDeployContext memory ctx, DeploySuite memory suite, uint256 chainId, address deployed)
        internal
    {
        address[] memory own = new address[](1);
        own[0] = deployed;
        LibRainDeployDeclaration.etchDependencyClosure(ctx, suite, own);
        deployParams(ctx.vm, suite, chainId, deployed);
    }

    /// Deploys the suite on `ctx.network` alone, under its chain id.
    /// @return Its address there, or zero where it records no clone on that network.
    function deployLocallyOnNetwork(LocalDeployContext memory ctx, DeploySuite memory suite)
        internal
        returns (address)
    {
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(suite.networks);
        uint256 chainId = 0;
        bool found = false;
        for (uint256 i = 0; i < configs.length; i++) {
            if (keccak256(bytes(configs[i].name)) == keccak256(bytes(ctx.network))) {
                chainId = configs[i].chainId;
                found = true;
                break;
            }
        }
        uint256[] memory recorded = addressChainIds(suite);
        if (!found || (recorded.length > 0 && !contains(recorded, chainId))) {
            return address(0);
        }
        address deployed = deployedAddress(ctx.d, suite, chainId);
        uint256 callerChainId = block.chainid;
        ctx.vm.chainId(chainId);
        deployOnNetwork(ctx, suite, chainId, deployed);
        ctx.vm.chainId(callerChainId);
        return deployed;
    }

    /// @return Whether `values` holds `value`.
    function contains(uint256[] memory values, uint256 value) internal pure returns (bool) {
        for (uint256 i = 0; i < values.length; i++) {
            if (values[i] == value) {
                return true;
            }
        }
        return false;
    }

    /// @return The entries of `addresses` that are in play.
    function inPlayAddresses(address[] memory addresses, bool[] memory inPlay)
        internal
        pure
        returns (address[] memory)
    {
        uint256 count = 0;
        for (uint256 i = 0; i < addresses.length; i++) {
            if (inPlay[i]) {
                count++;
            }
        }
        address[] memory kept = new address[](count);
        count = 0;
        for (uint256 i = 0; i < addresses.length; i++) {
            if (inPlay[i]) {
                kept[count++] = addresses[i];
            }
        }
        return kept;
    }

    /// @return Whether an entry of `addresses` before `index` that is in play equals the one at `index`.
    function deployedEarlier(address[] memory addresses, bool[] memory inPlay, uint256 index)
        internal
        pure
        returns (bool)
    {
        for (uint256 j = 0; j < index; j++) {
            if (inPlay[j] && addresses[j] == addresses[index]) {
                return true;
            }
        }
        return false;
    }

    /// Deploys the suite's clone, beacon proxy or registry beacon proxy on `block.chainid` alone.
    function deployLocallyOnChain(LocalDeployContext memory ctx, DeploySuite memory suite) internal {
        address[] memory own = new address[](1);
        own[0] = deployedAddress(ctx.d, suite, block.chainid);
        LibRainDeployDeclaration.etchDependencyClosure(ctx, suite, own);
        deployParams(ctx.vm, suite, block.chainid, own[0]);
    }

    /// Places the implementation a registry beacon proxy's local deploy step has its beacon serve on `chainId`, which
    /// is not a dependency: the step runs `initialize(data)` through it. Clones and beacon proxies need nothing more.
    function placeForDeployStep(LocalDeployContext memory ctx, DeploySuite memory suite, uint256 chainId) internal {
        if (!isRegistryBeaconProxy(suite)) {
            return;
        }
        address implementation =
            LibRainDeployRegistryBeaconProxy.beaconOnNetwork(registryBeaconProxyParams(suite), chainId).implementation;
        if (implementation.code.length == 0) {
            LibRainDeployDeclaration.placeDeployment(ctx, suite.suite, implementation);
        }
    }

    /// Appends a per-network release's extended networks record, read under the root in its own handler's config.
    function addRecordedNetworks(DeployDeclaration memory d, DeploySuite memory suite) internal view {
        if (!isPerNetwork(suite)) {
            return;
        }
        string memory root = layerConfig(d).extendedNetworksRoot;
        ChainDeploy[] memory extended =
            LibRainDeployExtendedNetworks.recordedExtendedNetworks(StdConstants.VM, root, suite.suite);
        suite.mechanismData = appendExtendedNetworks(suite, extended).mechanismData;
    }

    /// A clone or beacon proxy has no source of its own to verify: nothing is logged, whatever its artifact path.
    function logVerification(DeployDeclaration memory, Vm, string[] memory, DeploySuite memory, address[] memory)
        internal
        pure {}

    /// @param mechanismData A suite's mechanism data.
    /// @return Its leading word, or zero when it is shorter than one.
    function mechanismTag(bytes memory mechanismData) internal pure returns (bytes32) {
        if (mechanismData.length < 0x20) {
            return bytes32(0);
        }
        return abi.decode(mechanismData, (bytes32));
    }

    /// @param suite The suite.
    /// @return Whether it is a per-network clone or beacon proxy.
    function isPerNetwork(DeploySuite memory suite) internal view returns (bool) {
        bytes32 tag = mechanismTag(suite.mechanismData.get());
        return tag == CLONE_PER_NETWORK_MECHANISM || tag == BEACON_PROXY_PER_NETWORK_MECHANISM;
    }

    /// @param suite The suite.
    /// @return Whether it is a beacon proxy, per network or not.
    function isBeaconProxy(DeploySuite memory suite) internal view returns (bool) {
        bytes32 tag = mechanismTag(suite.mechanismData.get());
        return tag == BEACON_PROXY_MECHANISM || tag == BEACON_PROXY_PER_NETWORK_MECHANISM;
    }

    /// @param suite The suite.
    /// @return Whether it is a registry beacon proxy.
    function isRegistryBeaconProxy(DeploySuite memory suite) internal view returns (bool) {
        return mechanismTag(suite.mechanismData.get()) == REGISTRY_BEACON_PROXY_MECHANISM;
    }

    /// @param suite The suite.
    /// @return The payload its tag wraps.
    function payload(DeploySuite memory suite) internal view returns (bytes memory) {
        (, bytes memory data) = abi.decode(suite.mechanismData.get(), (bytes32, bytes));
        return data;
    }

    /// The address `params` derives as a beacon proxy or as a clone.
    /// @param beaconProxy Whether `params` is for a beacon proxy.
    /// @param params The factory call.
    /// @return The derived address.
    function paramsAddress(bool beaconProxy, CloneParams memory params) internal pure returns (address) {
        return beaconProxy
            ? LibRainDeployBeaconProxy.beaconProxyDeployedAddress(params)
            : LibRainDeployClone.cloneDeployedAddress(params);
    }

    /// @param suite A clone or beacon proxy suite.
    /// @param params One of its factory calls.
    /// @return The address `params` derives under `suite`'s mechanism.
    function paramsAddress(DeploySuite memory suite, CloneParams memory params) internal view returns (address) {
        return paramsAddress(isBeaconProxy(suite), params);
    }

    /// @param suite A registry beacon proxy suite.
    /// @return Its factory call.
    function registryBeaconProxyParams(DeploySuite memory suite)
        internal
        view
        returns (RegistryBeaconProxyParams memory)
    {
        return abi.decode(payload(suite), (RegistryBeaconProxyParams));
    }

    /// @param suite A clone or beacon proxy suite that is not per network.
    /// @return Its factory call.
    function cloneParams(DeploySuite memory suite) internal view returns (CloneParams memory) {
        return abi.decode(payload(suite), (CloneParams));
    }

    /// @param suite A per-network clone or beacon proxy suite.
    /// @return Its networks, refusing a stored deployed address and checking its networks.
    function cloneNetworks(DeploySuite memory suite) internal view returns (CloneNetworks memory) {
        if (suite.storedDeployedAddress != address(0)) {
            revert UnexpectedStoredDeployedAddress(suite.suite, suite.storedDeployedAddress);
        }
        CloneNetworks memory clones = abi.decode(payload(suite), (CloneNetworks));
        LibRainDeployClone.checkCloneNetworks(clones);
        return clones;
    }

    /// @param suite A clone or beacon proxy suite.
    /// @param chainId The network's chain id; ignored unless `suite` is per network.
    /// @return Its factory call on that network.
    function cloneParamsOn(DeploySuite memory suite, uint256 chainId) internal view returns (CloneParams memory) {
        if (isPerNetwork(suite)) {
            CloneNetworks memory clones = cloneNetworks(suite);
            return LibRainDeployClone.cloneNetworkParams(clones, LibRainDeployClone.cloneNetworkIndex(clones, chainId));
        }
        return cloneParams(suite);
    }

    /// @param suite A clone or beacon proxy suite.
    /// @param chainId The network's chain id.
    /// @return The address its factory call derives there.
    function deployedAddress(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        view
        returns (address)
    {
        if (isRegistryBeaconProxy(suite)) {
            return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(registryBeaconProxyParams(suite));
        }
        return paramsAddress(suite, cloneParamsOn(suite, chainId));
    }

    /// @param suite A clone or beacon proxy suite.
    /// @param chainId The network's chain id.
    /// @return Whether it records an address there; a per-network suite records only its own entries.
    /// @return The address it records there, or zero when none.
    function recordedAddress(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        view
        returns (bool, address)
    {
        if (isPerNetwork(suite)) {
            CloneNetworks memory clones = cloneNetworks(suite);
            (bool found, uint256 index) = LibRainDeployClone.findCloneNetwork(clones, chainId);
            return (found, found ? clones.networks[index].deployedAddress : address(0));
        }
        // forge-lint: disable-next-line(boolean-cst)
        return (true, suite.storedDeployedAddress);
    }

    /// @param suite A clone or beacon proxy suite.
    /// @return The chain id of each of its networks when per network, else none.
    function addressChainIds(DeploySuite memory suite) internal view returns (uint256[] memory) {
        if (!isPerNetwork(suite)) {
            return new uint256[](0);
        }
        CloneNetworks memory clones = cloneNetworks(suite);
        uint256[] memory chainIds = new uint256[](clones.networks.length);
        for (uint256 i = 0; i < clones.networks.length; i++) {
            chainIds[i] = clones.networks[i].chainId;
        }
        return chainIds;
    }

    /// @param suite A clone or beacon proxy suite.
    /// @param chainId The network's chain id.
    /// @return The `abi.encode`d factory call its step makes there.
    function deployStepData(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        view
        returns (bytes memory)
    {
        if (isRegistryBeaconProxy(suite)) {
            return
                abi.encode(
                    LibRainDeployRegistryBeaconProxy.narrowedToNetwork(registryBeaconProxyParams(suite), chainId)
                );
        }
        return abi.encode(cloneParamsOn(suite, chainId));
    }

    /// @param d The declaration.
    /// @param suite A clone or beacon proxy suite.
    /// @param chainIds The networks' chain ids.
    /// @return `referencesOn` each of `chainIds`, in order.
    function references(DeployDeclaration memory d, DeploySuite memory suite, uint256[] memory chainIds)
        internal
        view
        returns (uint256[][] memory)
    {
        uint256[][] memory perChain = new uint256[][](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            perChain[i] = referencesOn(d, suite, chainIds[i]);
        }
        return perChain;
    }

    /// @param suite A clone or beacon proxy suite.
    /// @param chainId The network's chain id.
    /// @return Its factory, implementation or beacon, and each word of its init data there; a registry beacon proxy's
    /// factory, registry, authority and beacon there, and each word of its init data.
    function referencesOn(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        view
        returns (uint256[] memory)
    {
        if (isRegistryBeaconProxy(suite)) {
            RegistryBeaconProxyParams memory registryParams = registryBeaconProxyParams(suite);
            RegistryBeaconOnNetwork memory entry =
                registryParams.beaconPerNetwork[LibRainDeployRegistryBeaconProxy.entryIndex(registryParams, chainId)];
            uint256[] memory named = new uint256[](4);
            named[0] = uint256(uint160(registryParams.factory));
            named[1] = uint256(uint160(registryParams.registry));
            named[2] = uint256(uint160(registryParams.authority));
            named[3] = uint256(uint160(entry.beacon));
            return LibRainDeployDeclaration.concatValues(named, LibRainDeployDeclaration.words(registryParams.data));
        }
        CloneParams memory params = cloneParamsOn(suite, chainId);
        uint256[] memory factoryAndImplementation = new uint256[](2);
        factoryAndImplementation[0] = uint256(uint160(params.factory));
        factoryAndImplementation[1] = uint256(uint160(params.implementation));
        return
            LibRainDeployDeclaration.concatValues(factoryAndImplementation, LibRainDeployDeclaration.words(params.data));
    }

    /// @param suite A clone or beacon proxy suite.
    /// @return Its `LibRainDeploy.deployStepToNetworks` step.
    function deployStep(DeployDeclaration memory, DeploySuite memory suite)
        internal
        view
        returns (function(Vm, string memory, address, bytes memory) internal returns (address))
    {
        if (isRegistryBeaconProxy(suite)) {
            return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep;
        }
        return
            isBeaconProxy(suite) ? LibRainDeployBeaconProxy.beaconProxyDeployStep : LibRainDeployClone.cloneDeployStep;
    }

    /// @param suite A clone or beacon proxy suite.
    /// @return The local twin of its `deployStep`.
    function deployStepLocally(DeployDeclaration memory, DeploySuite memory suite)
        internal
        view
        returns (function(Vm, address, bytes memory) internal returns (address))
    {
        if (isRegistryBeaconProxy(suite)) {
            return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStepLocally;
        }
        return isBeaconProxy(suite)
            ? LibRainDeployBeaconProxy.beaconProxyDeployStepLocally
            : LibRainDeployClone.cloneDeployStepLocally;
    }

    /// A per-network release with `extended` appended, each checked to derive the address it declares. Refuses
    /// `ExtendedNetworksUnexpected` for any on a suite that is not per network.
    /// @param suite A clone or beacon proxy release.
    /// @param extended The networks declared for it beyond those it records.
    /// @return The release with them.
    function appendExtendedNetworks(DeploySuite memory suite, ChainDeploy[] memory extended)
        internal
        view
        returns (DeploySuite memory)
    {
        if (extended.length == 0) {
            return suite;
        }
        if (!isPerNetwork(suite)) {
            revert ExtendedNetworksUnexpected(suite.suite);
        }
        CloneNetworks memory clones = cloneNetworks(suite);
        uint256 recorded = clones.networks.length;
        ChainDeploy[] memory networks = new ChainDeploy[](recorded + extended.length);
        for (uint256 i = 0; i < recorded; i++) {
            networks[i] = clones.networks[i];
        }
        for (uint256 i = 0; i < extended.length; i++) {
            networks[recorded + i] = extended[i];
        }
        clones.networks = networks;
        LibRainDeployClone.checkCloneNetworks(clones);
        for (uint256 i = recorded; i < networks.length; i++) {
            address derived = paramsAddress(suite, LibRainDeployClone.cloneNetworkParams(clones, i));
            if (derived != networks[i].deployedAddress) {
                revert ExtendedNetworkAddressMismatch(
                    suite.suite, networks[i].chainId, derived, networks[i].deployedAddress
                );
            }
        }
        return withPayload(suite, abi.encode(clones));
    }

    /// Refuses `ExtendedNetworkUnfrozen` for a per-network release on a network it neither records nor declares as
    /// extended.
    /// @param frozen The release with its extended networks.
    /// @param network The network's name.
    /// @param chainId The network's chain id.
    /// @param where The address checked on it.
    function checkNetworkFrozen(
        DeployDeclaration memory,
        DeploySuite memory frozen,
        string memory network,
        uint256 chainId,
        address where
    ) internal view {
        if (!isPerNetwork(frozen)) {
            return;
        }
        CloneNetworks memory clones = cloneNetworks(frozen);
        if (!hasChainId(clones.networks, clones.networks.length, chainId)) {
            revert ExtendedNetworkUnfrozen(frozen.suite, network, where);
        }
    }

    /// @param suite A beacon proxy suite.
    /// @param chainId The network's chain id.
    /// @return The beacon its factory call names there.
    function beacon(DeploySuite memory suite, uint256 chainId) internal view returns (address) {
        return cloneParamsOn(suite, chainId).implementation;
    }

    /// @param networks The networks.
    /// @param count How many leading entries of `networks` to search.
    /// @param chainId The chain id sought.
    /// @return Whether one of the first `count` of `networks` is on `chainId`.
    function hasChainId(ChainDeploy[] memory networks, uint256 count, uint256 chainId) internal pure returns (bool) {
        for (uint256 i = 0; i < count; i++) {
            if (networks[i].chainId == chainId) {
                return true;
            }
        }
        return false;
    }

    /// For a consumer's `expectedBytecodeHash` override.
    /// @param suite The suite.
    /// @param chainId The chain id.
    /// @return A registry beacon proxy's stored proxy code hash on `chainId`, else `suite.storedBytecodeHash`.
    function expectedBytecodeHash(DeploySuite memory suite, uint256 chainId) internal view returns (bytes32) {
        if (!isRegistryBeaconProxy(suite)) {
            return suite.storedBytecodeHash;
        }
        return LibRainDeployRegistryBeaconProxy.beaconOnNetwork(registryBeaconProxyParams(suite), chainId).proxyCodeHash;
    }

    /// @param suite A clone or beacon proxy suite.
    /// @param data The new payload.
    /// @return A deep copy of `suite` whose mechanism data wraps `data` under its tag; `suite` is not changed.
    function withPayload(DeploySuite memory suite, bytes memory data) internal view returns (DeploySuite memory) {
        DeploySuite memory copy = LibDeploySuiteCopy.copy(suite);
        copy.mechanismData = LibLazyBytes.inlined(abi.encode(mechanismTag(suite.mechanismData.get()), data));
        return copy;
    }

    /// Places `suite`'s clone, beacon proxy or registry beacon proxy on `chainId` at `expected`: a clone through its
    /// factory, either proxy by etching its frozen runtime code, the creation code checked against the params first.
    /// @param vm The Vm instance to etch with.
    /// @param suite The suite.
    /// @param chainId The network's chain id.
    /// @param expected The address its params derive there.
    function deployParams(Vm vm, DeploySuite memory suite, uint256 chainId, address expected) internal {
        if (isRegistryBeaconProxy(suite)) {
            checkRegistryBeaconProxyCreationCode(suite);
            RegistryBeaconOnNetwork memory onNetwork =
                LibRainDeployRegistryBeaconProxy.beaconOnNetwork(registryBeaconProxyParams(suite), chainId);
            LibRainDeployRegistryBeaconProxy.placeProxy(vm, expected, onNetwork.proxyRuntimeCode, onNetwork.beacon);
            return;
        }
        CloneParams memory params = cloneParamsOn(suite, chainId);
        bool beaconProxy = isBeaconProxy(suite);
        checkCloneCreationCode(suite, beaconProxy, params.implementation);
        if (beaconProxy) {
            // The frozen runtime code is generated by the repo's Build script and checked by the `Git is
            // clean` job, so it is placed rather than derived here.
            LibRainDeployRegistryBeaconProxy.placeProxy(
                vm, expected, suite.storedRuntimeCode.get(), params.implementation
            );
        } else {
            deployCloneParams(vm, suite.suite, beaconProxy, params, expected);
        }
    }

    /// Refuses `CloneCreationCodeMismatch` unless `suite`'s creation code is its mechanism's over `implementation`.
    /// @param suite The suite.
    /// @param beaconProxy Whether it is a beacon proxy.
    /// @param implementation The implementation, or the beacon for a beacon proxy.
    function checkCloneCreationCode(DeploySuite memory suite, bool beaconProxy, address implementation) internal view {
        if (
            suite.creationCode.hash()
                != keccak256(
                    beaconProxy
                        ? LibRainDeployBeaconProxy.beaconProxyCreationCode(implementation)
                        : LibRainDeployClone.cloneCreationCode(implementation)
                )
        ) {
            revert CloneCreationCodeMismatch(suite.suite);
        }
    }

    /// Refuses `CloneCreationCodeMismatch` unless `suite`'s creation code is the `RegistryBeaconProxy` creation code
    /// over its binding.
    /// @param suite A registry beacon proxy suite.
    function checkRegistryBeaconProxyCreationCode(DeploySuite memory suite) internal view {
        if (
            suite.creationCode.hash()
                != keccak256(
                    LibRainDeployRegistryBeaconProxy.registryBeaconProxyCreationCode(registryBeaconProxyParams(suite))
                )
        ) {
            revert CloneCreationCodeMismatch(suite.suite);
        }
    }

    /// Deploys one factory call locally, refusing a derivation mismatch.
    /// @param vm The Vm instance to deploy with.
    /// @param suite The suite key.
    /// @param beaconProxy Whether the call deploys a beacon proxy.
    /// @param params The factory call.
    /// @param expected Its derived address.
    function deployCloneParams(
        Vm vm,
        string memory suite,
        bool beaconProxy,
        CloneParams memory params,
        address expected
    ) internal {
        vm.etch(expected, hex"");
        vm.resetNonce(expected);
        bytes memory factoryCall = beaconProxy
            ? abi.encodeCall(
                ICloneableFactoryV6(params.factory).beaconProxyDeterministicOpenSalt,
                (params.implementation, params.data, params.salt)
            )
            : abi.encodeCall(
                ICloneableFactoryV6(params.factory).cloneDeterministicOpenSalt,
                (params.implementation, params.data, params.salt)
            );
        // slither-disable-next-line low-level-calls
        (bool success, bytes memory result) = params.factory.call(factoryCall);
        if (success) {
            address cloneAddress = abi.decode(result, (address));
            if (cloneAddress != expected) {
                revert CloneDerivationMismatch(suite, expected, cloneAddress);
            }
        }
        if (!success) {
            assembly ("memory-safe") {
                revert(add(result, 0x20), mload(result))
            }
        }
    }

    /// @param clone The clone declaration.
    /// @param chainIds The supported networks' chain ids.
    /// @return Its suite.
    function cloneSuite(CloneDeploy memory clone, uint256[] memory chainIds)
        internal
        view
        returns (DeploySuite memory)
    {
        return factorySuite(clone, chainIds, false);
    }

    /// @param proxy The beacon proxy declaration.
    /// @param chainIds The supported networks' chain ids.
    /// @return Its suite, carrying its declared runtime code.
    function beaconProxySuite(BeaconProxyDeploy memory proxy, uint256[] memory chainIds)
        internal
        view
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = factorySuite(
            CloneDeploy({
                suite: proxy.suite,
                factory: proxy.factory,
                implementation: proxy.beacon,
                data: proxy.data,
                initDataPerNetwork: proxy.initDataPerNetwork,
                initData: proxy.initData,
                salt: proxy.salt,
                dependencies: proxy.dependencies
            }),
            chainIds,
            true
        );
        suite.storedRuntimeCode = LibLazyBytes.inlined(proxy.runtimeCode);
        suite.storedBytecodeHash = keccak256(proxy.runtimeCode);
        return suite;
    }

    /// @param proxy The registry beacon proxy declaration.
    /// @return Its suite, carrying its declared runtime code.
    function registryBeaconProxySuite(RegistryBeaconProxyDeploy memory proxy)
        internal
        pure
        returns (DeploySuite memory)
    {
        RegistryBeaconProxyParams memory params = RegistryBeaconProxyParams({
            factory: proxy.factory,
            registry: proxy.registry,
            authority: proxy.authority,
            beaconName: proxy.beaconName,
            beaconPerNetwork: proxy.beaconPerNetwork,
            data: proxy.data,
            salt: proxy.salt
        });
        LibRainDeployRegistryBeaconProxy.checkProxyCode(params, proxy.runtimeCode);
        return DeploySuite({
            suite: proxy.suite,
            creationCode: LibLazyBytes.inlined(
                LibRainDeployRegistryBeaconProxy.registryBeaconProxyCreationCode(params)
            ),
            storedDeployedAddress: LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params),
            storedBytecodeHash: keccak256(proxy.runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(proxy.runtimeCode),
            artifactPath: REGISTRY_BEACON_PROXY_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(proxy.dependencies),
            mechanismData: LibLazyBytes.inlined(abi.encode(REGISTRY_BEACON_PROXY_MECHANISM, abi.encode(params))),
            networks: new string[](0),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// @param clone The declaration, a beacon proxy's beacon in `implementation`.
    /// @param chainIds The supported networks' chain ids.
    /// @param beaconProxy Whether it is a beacon proxy.
    /// @return Its suite. Refuses `CloneDataAmbiguous` for per-network init data alongside `data`.
    function factorySuite(CloneDeploy memory clone, uint256[] memory chainIds, bool beaconProxy)
        internal
        view
        returns (DeploySuite memory)
    {
        bytes memory mechanismData;
        address storedDeployedAddress = address(0);
        if (!clone.initDataPerNetwork) {
            CloneParams memory params = CloneParams({
                factory: clone.factory, implementation: clone.implementation, data: clone.data, salt: clone.salt
            });
            mechanismData = abi.encode(beaconProxy ? BEACON_PROXY_MECHANISM : CLONE_MECHANISM, abi.encode(params));
            storedDeployedAddress = paramsAddress(beaconProxy, params);
        } else {
            if (clone.data.length != 0) {
                revert CloneDataAmbiguous(clone.suite);
            }
            CloneNetworks memory clones = CloneNetworks({
                factory: clone.factory,
                implementation: clone.implementation,
                salt: clone.salt,
                networks: new ChainDeploy[](chainIds.length)
            });
            for (uint256 i = 0; i < chainIds.length; i++) {
                clones.networks[i] =
                    ChainDeploy({chainId: chainIds[i], data: clone.initData(chainIds[i]), deployedAddress: address(0)});
                clones.networks[i].deployedAddress =
                    paramsAddress(beaconProxy, LibRainDeployClone.cloneNetworkParams(clones, i));
            }
            mechanismData = abi.encode(
                beaconProxy ? BEACON_PROXY_PER_NETWORK_MECHANISM : CLONE_PER_NETWORK_MECHANISM, abi.encode(clones)
            );
        }
        DeploySuite memory snapshot = DeploySuite({
            suite: clone.suite,
            creationCode: LibLazyBytes.empty(),
            storedDeployedAddress: storedDeployedAddress,
            storedBytecodeHash: 0,
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: "",
            dependencies: LibLazyBytes.inlined(clone.dependencies),
            mechanismData: LibLazyBytes.inlined(mechanismData),
            networks: new string[](0),
            describedByMeta: LibLazyBytes.empty()
        });
        if (beaconProxy) {
            snapshot.creationCode =
                LibLazyBytes.inlined(LibRainDeployBeaconProxy.beaconProxyCreationCode(clone.implementation));
            snapshot.artifactPath = BEACON_PROXY_ARTIFACT_PATH;
        } else {
            snapshot.creationCode = LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(clone.implementation));
            snapshot.storedRuntimeCode = LibLazyBytes.inlined(LibRainDeployClone.cloneRuntimeCode(clone.implementation));
            snapshot.artifactPath = CLONE_ARTIFACT_PATH;
        }
        snapshot.storedBytecodeHash = snapshot.storedRuntimeCode.hash();
        return snapshot;
    }
}
