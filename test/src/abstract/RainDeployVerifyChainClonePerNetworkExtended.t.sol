// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase,
    UnrecordedOnNetwork
} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "rain-deploy-0.1.62/src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.62/src/lib/LibRainDeployZoltuMechanism.sol";
import {ChainDeploy, LibRainDeployExtendedNetworks} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {
    ExtendedNetworkAddressMismatch,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    PerNetworkCloneDeploys,
    etchPerNetworkCloneRelease,
    onlyFirstRecordedNetworkSuites,
    perNetworkCloneInitData,
    perNetworkCloneNetworks,
    perNetworkCloneReleaseAddress,
    perNetworkCloneReleaseAddressAt,
    perNetworkCloneReleaseAddresses,
    perNetworkCloneReleased
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {LocalForkBroadcast} from "../../abstract/LocalForkBroadcast.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {LibExtendedNetworksFixture} from "../../lib/LibExtendedNetworksFixture.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";
import {exampleCloneExternalDeployments} from "../../abstract/ExampleCloneDeploys.sol";
import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

/// @dev An admin Polygon was never broadcast with.
address constant MOVED_POLYGON_ADMIN = address(0xC4c4c4C4C4c4C4c4c4C4c4c4c4c4c4C4c4c4c4C4);

/// The address the release derives on Polygon under `MOVED_POLYGON_ADMIN`.
/// @return The address.
function movedReleaseAddress() pure returns (address) {
    return perNetworkCloneReleaseAddressAt(abi.encode(MOVED_POLYGON_ADMIN));
}

/// @title RainDeployVerifyChainClonePerNetworkExtendedTest
/// @notice The chain matrix, on local forks, over a per-network release recording Arbitrum One alone that was
/// broadcast to Polygon after its cut.
contract RainDeployVerifyChainClonePerNetworkExtendedTest is
    PerNetworkCloneDeploys,
    RainDeployVerifyChain,
    LocalForkBroadcast
{
    /// Whether `extendedNetworks` declares Polygon.
    bool internal sFrozen;

    /// The address `extendedNetworks` declares for Polygon.
    address internal sFrozenAddress;

    /// The record root the extended networks record is read from: one nothing writes to until `record` names
    /// another.
    string internal sExtendedRoot = "fixture-lib/extended-networks/verify-extended-none";

    /// Whether the declared release records Arbitrum One alone, as each test here sets; the inherited matrix tests
    /// check the committed release.
    bool internal sFirstNetworkOnly;

    /// The per-network clone layers reading extended networks under `sExtendedRoot`, the committed release, recording
    /// Arbitrum One alone once `sFirstNetworkOnly` is set.
    function declaration()
        internal
        view
        override(PerNetworkCloneDeploys, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, perNetworkCloneNetworks());
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployCloneMechanism.extend(d);
        LibRainDeployCloneMechanism.setExtendedNetworksRoot(d, sExtendedRoot);
        LibExternalDeployments.add(d, exampleCloneExternalDeployments());
        DeploySuite[] memory released = perNetworkCloneReleased();
        LibRainDeployDeclaration.addReleased(
            d, sFirstNetworkOnly ? onlyFirstRecordedNetworkSuites(released[0]) : released
        );
        return d;
    }

    /// Polygon at its original init data, as it was broadcast, once `sFrozen` is set.
    /// @param suite The release's suite key.
    /// @return The networks.
    function extendedNetworks(string memory suite) internal view returns (ChainDeploy[] memory) {
        if (!sFrozen || keccak256(bytes(suite)) != keccak256("per-network-clone@0_0_1")) {
            return new ChainDeploy[](0);
        }
        ChainDeploy[] memory networks = new ChainDeploy[](1);
        networks[0] = ChainDeploy({
            chainId: PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
            data: perNetworkCloneInitData(PER_NETWORK_CLONE_POLYGON_CHAIN_ID),
            deployedAddress: sFrozenAddress
        });
        return networks;
    }

    /// Records what `extendedNetworks` now declares, as the build would, under a fixture root of its own after
    /// removing whatever an earlier run left there.
    /// @param label The fixture root's directory under `fixture-lib/extended-networks`, one per test.
    function record(string memory label) internal {
        sExtendedRoot =
            LibExtendedNetworksFixture.freshRoot(vm, "fixture-lib/extended-networks", label, "per-network-clone@0_0_1");
        LibRainDeployExtendedNetworks.writeExtendedNetworks(
            vm, sExtendedRoot, "per-network-clone@0_0_1", extendedNetworks("per-network-clone@0_0_1")
        );
    }

    /// Puts the release's dependencies, and its clone at its original address on each network, on every fork.
    function setUp() external {
        etchPerNetworkCloneRelease(vm, declaration(), declaration().released[0], perNetworkCloneReleaseAddresses());
        sFrozenAddress = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
    }

    /// Broadcasts the declared release to every declared network on local forks.
    /// @return Where it is on each network.
    function externalCheckOnLocalForks() external returns (address[] memory) {
        DeployDeclaration memory d = declaration();
        return this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(d.released[0]), d.networks);
    }

    /// Unfrozen, Polygon is refused as unrecorded before any fork while the release's clone is live at its broadcast
    /// address there.
    function testUnfrozenNetworkLiveAtItsBroadcastAddressIsRefused() external {
        sFirstNetworkOnly = true;
        assertGt(sFrozenAddress.code.length, 0);
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                UnrecordedOnNetwork.selector, "per-network-clone@0_0_1", PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        this.externalCheckOnLocalForks();
    }

    /// Broadcasts the declared release to Polygon alone on local forks.
    function externalCheckPolygonOnLocalForks() external {
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.POLYGON;
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(declaration().released[0]), networks);
    }

    /// Unfrozen, Polygon is refused as unrecorded even when a dependency is missing there: what the network lacks is a
    /// record, and the dependency check would describe a release the matrix cannot place on it.
    function testUnfrozenNetworkMissingADependencyIsRefusedAsUnrecorded() external {
        sFirstNetworkOnly = true;
        DeploySuite memory release = declaration().released[0];
        assertGt(release.dependencies.get().length, 0);
        vm.etch(release.dependencies.get()[0].dependency.deployedAddress, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                UnrecordedOnNetwork.selector, "per-network-clone@0_0_1", PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        this.externalCheckPolygonOnLocalForks();
    }

    /// Frozen, Polygon is checked at the address it was broadcast to.
    function testFrozenNetworkIsCheckedAtItsFrozenAddress() external {
        sFirstNetworkOnly = true;
        sFrozen = true;
        record("verify-extended-frozen");
        address[] memory deployed = this.externalCheckOnLocalForks();
        assertEq(deployed[1], sFrozenAddress);
    }

    /// A declared network the release's extended networks record does not hold is, to the matrix, unrecorded: the
    /// check reads the record alone, so Polygon is refused before any fork.
    function testDeclaredNetworkWithoutARecordIsRefused() external {
        sFirstNetworkOnly = true;
        sFrozen = true;
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                UnrecordedOnNetwork.selector, "per-network-clone@0_0_1", PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        this.externalCheckOnLocalForks();
    }

    /// A frozen network whose address its init data does not derive is refused before any fork.
    function testFrozenNetworkAtAnotherAddressIsRefused() external {
        sFirstNetworkOnly = true;
        sFrozen = true;
        address derived = sFrozenAddress;
        sFrozenAddress = movedReleaseAddress();
        record("verify-extended-misdeclared");
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                ExtendedNetworkAddressMismatch.selector,
                "per-network-clone@0_0_1",
                PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
                derived,
                sFrozenAddress
            )
        );
        this.externalCheckOnLocalForks();
    }
}
