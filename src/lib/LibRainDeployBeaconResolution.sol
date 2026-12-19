// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {StdConstants} from "forge-std-1.17.0/src/StdConstants.sol";
import {
    DeployDeclaration,
    DeployMechanismHandler,
    DeploySuite,
    DerivationSnapshotRevertFailed
} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {LibDeploySuiteCopy} from "rain-deploy-0.1.62/src/lib/LibDeploySuiteCopy.sol";
import {NoDerivedDeployment} from "rain-deploy-0.1.62/src/abstract/RainDeployVerifyBase.sol";
import {DerivedDeploy, LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";
import {ChainBeacon, DeployBeacon, LibRainDeployBeacon} from "./LibRainDeployBeacon.sol";
import {LibRainDeployCloneMechanism} from "./LibRainDeployCloneMechanism.sol";
import {
    BeaconNamedTwice,
    BeaconProbe,
    BeaconSeatedImplementation,
    BeaconSeatedOwner,
    BeaconUnnamed,
    LibRainDeployCloneOnChainChecks
} from "./LibRainDeployCloneOnChainChecks.sol";
import {BeaconDeclaredTwice, BeaconOnUncheckedNetwork} from "./LibRainDeployBeaconDeclarationChecks.sol";

/// Thrown when a suite a beacon names, as its implementation or as itself, is not released.
/// @param suite The declared key.
error BeaconSuiteNotReleased(string suite);

/// Thrown when a chain id is not among the declared networks.
/// @param chainId The chain id.
error ChainIdNotDeclared(uint256 chainId);

/// A beacon with every suite it names resolved on its network.
/// @param chainId The beacon's network.
/// @param beacon The declaration, its `beacon` and `beaconCodeHash` derived when it names `beaconSuite`.
/// @param suite The beacon's suite's index in `d.released` when it names `beaconSuite`.
/// @param derived The beacon's suite's derivation when it names `beaconSuite`.
/// @param implementations Each state's implementation suite's index in `d.released`, indexed as
/// `LibRainDeployBeacon.stateAt`.
/// @param implementationAddresses Each state's implementation address on the beacon's network.
/// @param implementationDerived Each state's implementation derivation.
struct ResolvedBeacon {
    uint256 chainId;
    DeployBeacon beacon;
    uint256 suite;
    DerivedDeploy derived;
    uint256[] implementations;
    address[] implementationAddresses;
    DerivedDeploy[] implementationDerived;
}

/// @title LibRainDeployBeaconResolution
/// @notice Resolves the declared beacons, and every released suite they name, on the networks checked.
library LibRainDeployBeaconResolution {
    /// The `CLONE_MECHANISM` handler's `checkNetworks`: resolves the declared beacons on `networks`, stores them in the
    /// layer config's `resolvedBeacons` and returns their chain ids.
    /// @param d The declaration, extended, mutated.
    /// @param networks The networks checked.
    /// @return Each resolved beacon's chain id, in declaration order.
    function checkNetworks(DeployDeclaration memory d, SupportedNetwork[] memory networks)
        internal
        returns (uint256[] memory)
    {
        ResolvedBeacon[] memory resolved = resolveBeacons(d, networks);
        LibRainDeployCloneMechanism.setResolvedBeacons(d, resolved);
        uint256[] memory chainIds = new uint256[](resolved.length);
        for (uint256 i = 0; i < resolved.length; i++) {
            chainIds[i] = resolved[i].chainId;
        }
        return chainIds;
    }

    /// The `CLONE_MECHANISM` handler's `checkNetwork`: each beacon `checkNetworks` resolved on `chainId`, in order.
    /// @param d The declaration, extended.
    /// @param network The selected fork's network.
    /// @param chainId Its chain id.
    function checkNetwork(DeployDeclaration memory d, string memory network, uint256 chainId) internal view {
        ResolvedBeacon[] memory resolved = LibRainDeployCloneMechanism.layerConfig(d).resolvedBeacons;
        for (uint256 i = 0; i < resolved.length; i++) {
            if (resolved[i].chainId == chainId) {
                checkResolvedBeacon(d, network, resolved[i]);
            }
        }
    }

    /// The beacon's suite, when named, live with its dependencies and derived code; the beacon at its applied state;
    /// that state's implementation suite live with its dependencies and derived code.
    /// @param d The declaration the beacon was resolved against.
    /// @param network The selected fork's network.
    /// @param resolved The beacon, resolved on the selected fork's chain id.
    function checkResolvedBeacon(DeployDeclaration memory d, string memory network, ResolvedBeacon memory resolved)
        internal
        view
    {
        DeployBeacon memory beacon = resolved.beacon;
        // Deliberately rechecked by `checkBeacon`, which holds a beacon to its code hash on its own.
        if (bytes(beacon.beaconSuite).length != 0) {
            checkSuiteOnNetwork(network, resolved.chainId, d.released[resolved.suite], resolved.derived, beacon.beacon);
        }
        uint256 state = LibRainDeployBeacon.appliedState(network, resolved.chainId, beacon);
        LibRainDeployBeacon.checkBeacon(
            network, beacon, resolved.implementationAddresses[state], LibRainDeployBeacon.stateAt(beacon, state).owner
        );
        checkSuiteOnNetwork(
            network,
            resolved.chainId,
            d.released[resolved.implementations[state]],
            resolved.implementationDerived[state],
            resolved.implementationAddresses[state]
        );
    }

    /// @param network The selected fork's network.
    /// @param chainId The chain id the suite was resolved on, whose derived code hash it is held to.
    /// @param suite The suite.
    /// @param derived Its derivation.
    /// @param deployedAddress Its address on the selected fork.
    function checkSuiteOnNetwork(
        string memory network,
        uint256 chainId,
        DeploySuite memory suite,
        DerivedDeploy memory derived,
        address deployedAddress
    ) internal view {
        LibRainDeploy.checkNetworkDependencies(network, suite.dependencies.get());
        LibRainDeploy.checkDeployedCode(network, deployedAddress, LibRainDeploy.derivedBytecodeHash(derived, chainId));
    }

    /// When a beacon is declared, `BeaconOnUncheckedNetwork` for any beacon off `d.networks` before resolving any; then,
    /// for each beacon on `networks`, `resolveBeacon`'s refusals and `BeaconDeclaredTwice` for one at an address an
    /// earlier one on its network resolved to.
    /// @param d The declaration, extended.
    /// @param networks The networks whose beacons to resolve.
    /// @return Each declared beacon on one of `networks`, resolved on it, in declaration order.
    function resolveBeacons(DeployDeclaration memory d, SupportedNetwork[] memory networks)
        internal
        returns (ResolvedBeacon[] memory)
    {
        ChainBeacon[] memory chainBeacons = LibRainDeployCloneMechanism.layerConfig(d).beacons;
        if (chainBeacons.length == 0) {
            return new ResolvedBeacon[](0);
        }
        return resolveBeaconsOn(d, chainBeacons, LibRainDeploy.declaredNetworkConfigs(d.networks), networks);
    }

    /// `resolveBeacons` on every declared network, reading `d.networks` only when a beacon is declared.
    /// @param d The declaration, extended.
    /// @return Each declared beacon, resolved on its network, in declaration order.
    function resolveDeclaredBeacons(DeployDeclaration memory d) internal returns (ResolvedBeacon[] memory) {
        ChainBeacon[] memory chainBeacons = LibRainDeployCloneMechanism.layerConfig(d).beacons;
        if (chainBeacons.length == 0) {
            return new ResolvedBeacon[](0);
        }
        SupportedNetwork[] memory supported = LibRainDeploy.declaredNetworkConfigs(d.networks);
        return resolveBeaconsOn(d, chainBeacons, supported, supported);
    }

    /// `resolveBeacons`'s refusals and resolution, over declarations already read.
    /// @param d The declaration, extended.
    /// @param chainBeacons The declared beacons.
    /// @param supported `d.networks`' catalogue entries.
    /// @param networks The networks whose beacons to resolve.
    /// @return Each of `chainBeacons` on one of `networks`, resolved on it, in declaration order.
    function resolveBeaconsOn(
        DeployDeclaration memory d,
        ChainBeacon[] memory chainBeacons,
        SupportedNetwork[] memory supported,
        SupportedNetwork[] memory networks
    ) internal returns (ResolvedBeacon[] memory) {
        uint256 onNetworks = 0;
        for (uint256 beaconIndex = 0; beaconIndex < chainBeacons.length; beaconIndex++) {
            uint256 chainId = chainBeacons[beaconIndex].chainId;
            if (!LibRainDeploy.hasChainId(supported, chainId)) {
                revert BeaconOnUncheckedNetwork(chainId, beaconIndex);
            }
            if (LibRainDeploy.hasChainId(networks, chainId)) {
                onNetworks++;
            }
        }
        ResolvedBeacon[] memory resolved = new ResolvedBeacon[](onNetworks);
        uint256 resolvedIndex = 0;
        // One index for every derivation in the loop, so it is built at most once.
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        for (uint256 beaconIndex = 0; beaconIndex < chainBeacons.length; beaconIndex++) {
            uint256 chainId = chainBeacons[beaconIndex].chainId;
            if (LibRainDeploy.hasChainId(networks, chainId)) {
                ResolvedBeacon memory beacon = resolveBeacon(
                    d, index, chainBeacons[beaconIndex].beacon, chainId, networkName(networks, chainId), beaconIndex
                );
                for (uint256 earlier = 0; earlier < resolvedIndex; earlier++) {
                    if (resolved[earlier].chainId == chainId && resolved[earlier].beacon.beacon == beacon.beacon.beacon)
                    {
                        revert BeaconDeclaredTwice(chainId, beaconIndex);
                    }
                }
                resolved[resolvedIndex++] = beacon;
            }
        }
        return resolved;
    }

    /// Refuses `BeaconNamedTwice` and `BeaconUnnamed`, `BeaconSuiteNotReleased` through `resolveReleased`,
    /// `LibRainDeployBeacon.checkTransitionMigrations`'s refusals, those of each named suite's address and derivation
    /// on `chainId`, and `checkSeatedState`'s for a beacon named by `beaconSuite`.
    /// @param d The declaration, extended.
    /// @param index `d`'s suite index.
    /// @param declaration The beacon, left unwritten so one declaration can be resolved on several networks.
    /// @param chainId The beacon's network.
    /// @param beaconIndex The beacon's index in the declared beacons, for the refusal.
    /// @return The beacon, resolved on `chainId`.
    function resolveBeacon(
        DeployDeclaration memory d,
        DeploySuiteIndex memory index,
        DeployBeacon memory declaration,
        uint256 chainId,
        string memory network,
        uint256 beaconIndex
    ) internal returns (ResolvedBeacon memory) {
        DeployBeacon memory beacon = DeployBeacon({
            beaconSuite: declaration.beaconSuite,
            beacon: declaration.beacon,
            beaconCodeHash: declaration.beaconCodeHash,
            initial: declaration.initial,
            transitions: declaration.transitions
        });
        // Fields read only when `beaconSuite` assigns them.
        // slither-disable-next-line uninitialized-local
        ResolvedBeacon memory resolved;
        if (bytes(beacon.beaconSuite).length != 0) {
            if (beacon.beacon != address(0) || beacon.beaconCodeHash != bytes32(0)) {
                revert BeaconNamedTwice(chainId, beaconIndex);
            }
            DeploySuite memory suite;
            (resolved.suite, suite, resolved.derived) = resolveReleased(d, index, beacon.beaconSuite);
            beacon.beacon =
                d.mechanisms[LibRainDeployDeclaration.mechanismIndexOf(d, suite)].deployedAddress(d, suite, chainId);
            beacon.beaconCodeHash = LibRainDeploy.derivedBytecodeHash(resolved.derived, chainId);
        } else if (beacon.beacon == address(0) || beacon.beaconCodeHash == bytes32(0)) {
            revert BeaconUnnamed(chainId, beaconIndex);
        }
        LibRainDeployBeacon.checkTransitionMigrations(chainId, beacon);
        resolved.chainId = chainId;
        resolved.beacon = beacon;
        resolveImplementations(d, index, resolved);
        if (bytes(beacon.beaconSuite).length != 0) {
            checkSeatedState(d, index, resolved, network, beaconIndex);
        }
        return resolved;
    }

    /// Resolves each state's implementation suite, address and derivation on `resolved.chainId`.
    /// @param d The declaration, extended.
    /// @param index `d`'s suite index.
    /// @param resolved The beacon, its `chainId` and `beacon` set, its implementations written.
    function resolveImplementations(
        DeployDeclaration memory d,
        DeploySuiteIndex memory index,
        ResolvedBeacon memory resolved
    ) internal {
        uint256 states = resolved.beacon.transitions.length + 1;
        resolved.implementations = new uint256[](states);
        resolved.implementationAddresses = new address[](states);
        resolved.implementationDerived = new DerivedDeploy[](states);
        for (uint256 state = 0; state < states; state++) {
            (uint256 releasedIndex, DeploySuite memory suite, DerivedDeploy memory derived) =
                resolveReleased(d, index, LibRainDeployBeacon.stateAt(resolved.beacon, state).implementation);
            resolved.implementations[state] = releasedIndex;
            resolved.implementationAddresses[state] = d.mechanisms[LibRainDeployDeclaration.mechanismIndexOf(
                    d, suite
                )].deployedAddress(d, suite, resolved.chainId);
            resolved.implementationDerived[state] = derived;
        }
    }

    /// Refuses `BeaconSuiteNotReleased` when `key` is not in `d.released`; resolves and derives the released suite.
    /// @param d The declaration, extended.
    /// @param index `d`'s suite index.
    /// @param key The key a beacon names.
    /// @return The suite's index in `d.released`.
    /// @return A copy of the released suite, resolved by its form on every declared network.
    /// @return The suite's derivation.
    function resolveReleased(DeployDeclaration memory d, DeploySuiteIndex memory index, string memory key)
        internal
        returns (uint256, DeploySuite memory, DerivedDeploy memory)
    {
        uint256 releasedIndex = LibRainDeployDeclaration.suiteIndex(d.released, key);
        if (releasedIndex == d.released.length) {
            revert BeaconSuiteNotReleased(key);
        }
        DeploySuite memory suite = LibDeploySuiteCopy.copy(d.released[releasedIndex]);
        return (releasedIndex, suite, deriveDeployment(d, index, suite));
    }

    /// Derives a suite through its own mechanism under a reverted snapshot, as core `deriveDeployment` does.
    /// @param d The declaration, extended.
    /// @param index `d`'s suite index.
    /// @param suite The suite.
    /// @return The addresses and code hash the suite's mechanism produces.
    function deriveDeployment(DeployDeclaration memory d, DeploySuiteIndex memory index, DeploySuite memory suite)
        internal
        returns (DerivedDeploy memory)
    {
        Vm vm = StdConstants.VM;
        uint256[] memory chainIds = LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(suite.networks));
        address[] memory deployedAddresses = new address[](chainIds.length);
        bytes32[] memory bytecodeHashes = new bytes32[](chainIds.length);
        LocalDeployContext memory ctx = LocalDeployContext({d: d, index: index, vm: vm, network: ""});
        DeployMechanismHandler memory mechanism = d.mechanisms[LibRainDeployDeclaration.mechanismIndexOf(d, suite)];
        uint256 callerChainId = block.chainid;
        bool anyDerived = false;
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshotId = vm.snapshotState();
            vm.chainId(chainIds[i]);
            ctx.network = suite.networks[i];
            deployedAddresses[i] = mechanism.deployLocally(ctx, suite);
            bytecodeHashes[i] = deployedAddresses[i].codehash;
            anyDerived = anyDerived || deployedAddresses[i] != address(0);
            if (!vm.revertToState(snapshotId)) {
                revert DerivationSnapshotRevertFailed(suite.suite, snapshotId);
            }
        }
        vm.chainId(callerChainId);
        if (!anyDerived) {
            revert NoDerivedDeployment(suite.suite);
        }
        return DerivedDeploy({
            suite: suite.suite, chainIds: chainIds, deployedAddresses: deployedAddresses, bytecodeHashes: bytecodeHashes
        });
    }

    /// Deploys the beacon's suite locally under its chain id and refuses `BeaconSeatedOwner` or
    /// `BeaconSeatedImplementation` when the beacon answers `owner()` or `implementation()` other than the initial
    /// state. A read that reverts or answers nothing is left to `LibRainDeployBeacon.checkBeacon`.
    /// @param d The declaration, extended.
    /// @param index `d`'s suite index.
    /// @param resolved The beacon, resolved and named by `beaconSuite`.
    /// @param beaconIndex The beacon's index in the declared beacons, for the refusal.
    function checkSeatedState(
        DeployDeclaration memory d,
        DeploySuiteIndex memory index,
        ResolvedBeacon memory resolved,
        string memory network,
        uint256 beaconIndex
    ) internal {
        BeaconProbe memory probe = LibRainDeployCloneOnChainChecks.probeBeacon(
            d,
            index,
            LibDeploySuiteCopy.copy(d.released[resolved.suite]),
            resolved.beacon.beacon,
            resolved.chainId,
            network
        );
        if (LibRainDeployCloneOnChainChecks.seatsOther(probe.ownerAnswered, probe.owner, resolved.beacon.initial.owner))
        {
            revert BeaconSeatedOwner(resolved.chainId, beaconIndex, probe.owner);
        }
        if (LibRainDeployCloneOnChainChecks.seatsOther(
                probe.implementationAnswered, probe.implementation, resolved.implementationAddresses[0]
            )) {
            revert BeaconSeatedImplementation(resolved.chainId, beaconIndex, probe.implementation);
        }
    }

    function networkName(SupportedNetwork[] memory networks, uint256 chainId) internal pure returns (string memory) {
        for (uint256 i = 0; i < networks.length; i++) {
            if (networks[i].chainId == chainId) {
                return networks[i].name;
            }
        }
        revert ChainIdNotDeclared(chainId);
    }
}
