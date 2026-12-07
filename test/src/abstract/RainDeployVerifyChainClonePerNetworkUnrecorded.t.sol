// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeploySuite, UnrecordedOnNetwork} from "rain-deploy-0.1.53/src/abstract/RainDeploySuitesBase.sol";
import {ICloneableFactoryV4} from "../../../src/interface/deprecated/ICloneableFactoryV4.sol";
import {RainDeployVerifyChain} from "rain-deploy-0.1.53/src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy} from "rain-deploy-0.1.53/src/lib/LibRainDeploy.sol";
import {ExtendedNetworkUnfrozen, LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {CloneNetworks} from "../../../src/lib/LibRainDeployClone.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    PerNetworkCloneDeploys,
    etchPerNetworkCloneRelease,
    onlyFirstRecordedNetworkSuites,
    perNetworkCloneReleaseAddress,
    perNetworkCloneReleaseAddresses
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {LocalForkBroadcast} from "../../abstract/LocalForkBroadcast.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";

/// @title RainDeployVerifyChainClonePerNetworkUnrecordedTest
/// @notice The chain matrix over a per-network clone release cut when the repo supported Arbitrum
/// One alone, in a repo that now supports Polygon too.
contract RainDeployVerifyChainClonePerNetworkUnrecordedTest is
    PerNetworkCloneDeploys,
    RainDeployVerifyChain,
    LocalForkBroadcast
{
    /// Puts the release's dependencies, and its clone at the address for each network, on every
    /// fork.
    function setUp() external {
        etchPerNetworkCloneRelease(vm, declaration().released[0], perNetworkCloneReleaseAddresses());
    }

    /// Broadcasts the first of `suites` to every declared network on local forks.
    /// @param suites The suites.
    function externalCheckDeployedOnSupportedNetworks(DeploySuite[] memory suites) external {
        this.externalBroadcastLocally(suites[0], declaration().networks);
    }

    /// Broadcasts the first of `suites` to its own networks on local forks.
    /// @param suites The suites.
    function externalCheckOnLocalForks(DeploySuite[] memory suites) external {
        this.externalBroadcastLocally(suites[0], suites[0].networks);
    }

    /// @return Arbitrum One, as the networks a suite is broadcast to there alone.
    function arbitrumOnly() internal pure returns (string[] memory) {
        string[] memory arbitrum = new string[](1);
        arbitrum[0] = LibRainDeploy.ARBITRUM_ONE;
        return arbitrum;
    }

    /// The release, recording Arbitrum One alone.
    /// @return It, as the one suite to broadcast.
    function arbitrumOnlyRelease() internal view returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = onlyFirstRecordedNetworkSuites(declaration().released[0]);
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(suites[0]), (CloneNetworks));
        assertEq(clones.networks.length, 1);
        assertEq(clones.networks[0].chainId, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        assertEq(
            clones.networks[0].deployedAddress, perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID)
        );
        return suites;
    }

    /// The release is refused on Polygon as unfrozen, naming the Polygon init data's address, whether
    /// its clone is there or that address is empty.
    function testUnrecordedNetworkIsRefusedAsUnfrozenWhetherOrNotItsCloneIsLive() external {
        DeploySuite[] memory suites = arbitrumOnlyRelease();
        address polygonAddress = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        vm.expectRevert(
            abi.encodeWithSelector(
                ExtendedNetworkUnfrozen.selector, "per-network-clone@0_0_1", LibRainDeploy.POLYGON, polygonAddress
            )
        );
        this.externalCheckDeployedOnSupportedNetworks(suites);

        vm.etch(polygonAddress, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                ExtendedNetworkUnfrozen.selector, "per-network-clone@0_0_1", LibRainDeploy.POLYGON, polygonAddress
            )
        );
        this.externalCheckDeployedOnSupportedNetworks(suites);
    }

    /// A release no candidate is named by takes no network from one, and is refused before any fork.
    function testReleaseNoCandidateNamesIsRefusedOnItsUnrecordedNetworkBeforeAnyFork() external {
        DeploySuite[] memory suites = arbitrumOnlyRelease();
        suites[0].suite = "other-clone@0_0_1";
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                UnrecordedOnNetwork.selector, "other-clone@0_0_1", PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        this.externalCheckDeployedOnSupportedNetworks(suites);
    }

    /// An unrecorded network the release does not declare is refused as unfrozen before any network is forked or any
    /// suite is derived.
    function testUnrecordedNetworkIsRefusedAsUnfrozenBeforeAnyFork() external {
        DeploySuite[] memory suites = arbitrumOnlyRelease();
        address factory = abi.decode(LibRainDeployCloneMechanism.payload(suites[0]), (CloneNetworks)).factory;
        vm.expectCall(factory, abi.encodeWithSelector(ICloneableFactoryV4.cloneDeterministicOpenSalt.selector), 0);
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                ExtendedNetworkUnfrozen.selector,
                "per-network-clone@0_0_1",
                LibRainDeploy.POLYGON,
                perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID)
            )
        );
        this.externalCheckDeployedOnSupportedNetworks(suites);
    }

    /// A release broadcast only to its recorded network is not refused as unfrozen.
    function testUnrecordedNetworkNotRequiredIsNotRefusedAsUnfrozen() external {
        DeploySuite[] memory suites = arbitrumOnlyRelease();
        suites[0].networks = arbitrumOnly();
        this.externalCheckOnLocalForks(suites);
    }
}
