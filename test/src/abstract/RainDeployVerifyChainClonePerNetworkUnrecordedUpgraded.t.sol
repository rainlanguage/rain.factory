// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {DeploySuite, UnrecordedOnNetwork} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "rain-deploy-0.1.60/src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {CloneDeploy, CloneNetworks} from "../../../src/lib/LibRainDeployClone.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    etchPerNetworkCloneRelease,
    onlyFirstRecordedNetworkSuites,
    perNetworkCloneReleaseAddress,
    perNetworkCloneReleaseAddresses
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {
    UpgradedPerNetworkCloneDeploys,
    upgradedPerNetworkClone,
    upgradedPerNetworkCloneAddress
} from "../../abstract/UpgradedPerNetworkCloneDeploys.sol";
import {LocalForkBroadcast} from "../../abstract/LocalForkBroadcast.sol";

/// @title RainDeployVerifyChainClonePerNetworkUnrecordedUpgradedTest
/// @notice The chain matrix over a per-network clone release cut when the repo supported Arbitrum
/// One alone, in a repo that now supports Polygon too and whose current per-network clone has since moved to
/// another factory, implementation and salt.
contract RainDeployVerifyChainClonePerNetworkUnrecordedUpgradedTest is
    UpgradedPerNetworkCloneDeploys,
    RainDeployVerifyChain,
    LocalForkBroadcast
{
    /// Puts the release's dependencies, and its clone at the release's address for each network, on
    /// every fork.
    function setUp() external {
        etchPerNetworkCloneRelease(vm, declaration(), declaration().released[0], perNetworkCloneReleaseAddresses());
    }

    /// Broadcasts the first of `suites` to every declared network on local forks.
    /// @param suitesEncoded The suites.
    function externalCheckDeployedOnSupportedNetworks(EncodableDeploySuite[] memory suitesEncoded) external {
        DeploySuite[] memory suites = LibEncodableDeploySuite.lazy(suitesEncoded);
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(suites[0]), declaration().networks);
    }

    /// The release is refused on Polygon as unrecorded, whether its clone is at the release-derived
    /// Polygon address or that address is empty.
    function testUnrecordedNetworkIsRefusedAsUnrecorded() external {
        DeploySuite[] memory suites = onlyFirstRecordedNetworkSuites(declaration().released[0]);
        CloneNetworks memory release = abi.decode(LibRainDeployCloneMechanism.payload(suites[0]), (CloneNetworks));
        assertEq(release.networks.length, 1);
        assertEq(release.networks[0].chainId, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        CloneDeploy memory upgraded = upgradedPerNetworkClone();
        assertNotEq(upgraded.factory, release.factory);
        assertNotEq(upgraded.implementation, release.implementation);
        assertNotEq(upgraded.salt, release.salt);

        address polygonAddress = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertNotEq(polygonAddress, upgradedPerNetworkCloneAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID));
        assertEq(upgradedPerNetworkCloneAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID).code.length, 0);
        assertEq(upgraded.implementation.code.length, 0);
        assertEq(upgraded.factory.code.length, 0);

        vm.expectRevert(
            abi.encodeWithSelector(
                UnrecordedOnNetwork.selector, "per-network-clone@0_0_1", PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        this.externalCheckDeployedOnSupportedNetworks(LibEncodableDeploySuite.encodable(suites));

        vm.etch(polygonAddress, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                UnrecordedOnNetwork.selector, "per-network-clone@0_0_1", PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        this.externalCheckDeployedOnSupportedNetworks(LibEncodableDeploySuite.encodable(suites));
    }
}
