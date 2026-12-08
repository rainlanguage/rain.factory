// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.54/src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "rain-deploy-0.1.54/src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy} from "rain-deploy-0.1.54/src/lib/LibRainDeploy.sol";
import {ExtendedNetworkUnfrozen, LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {CloneDeploy, CloneNetworks} from "../../../src/lib/LibRainDeployClone.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    etchPerNetworkCloneRelease,
    onlyFirstRecordedNetwork,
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
/// One alone, in a repo that now supports Polygon too and whose candidate has since moved to
/// another factory, implementation and salt.
contract RainDeployVerifyChainClonePerNetworkUnrecordedUpgradedTest is
    UpgradedPerNetworkCloneDeploys,
    RainDeployVerifyChain,
    LocalForkBroadcast
{
    /// Puts the release's dependencies, and its clone at the release's address for each network, on
    /// every fork.
    function setUp() external {
        etchPerNetworkCloneRelease(vm, declaration().released[0], perNetworkCloneReleaseAddresses());
    }

    /// Broadcasts the first of `suites` to every declared network on local forks.
    /// @param suites The suites.
    function externalCheckDeployedOnSupportedNetworks(DeploySuite[] memory suites) external {
        this.externalBroadcastLocally(suites[0], declaration().networks);
    }

    /// The release takes Polygon at the candidate's init data under its own implementation.
    function testUnrecordedNetworkTakesTheCandidatesDataUnderTheReleasesImplementation() external view {
        DeployDeclaration memory d = declaration();
        DeploySuite memory suite = onlyFirstRecordedNetwork(d.released[0]);
        addCandidateNetworks(d, suite, LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(d.networks)));
        CloneNetworks memory extended = abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneNetworks));
        assertEq(extended.networks.length, 2);
        assertEq(extended.networks[1].chainId, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertEq(
            extended.networks[1].deployedAddress, perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID)
        );
    }

    /// The release is refused on Polygon as unfrozen, naming the release-derived Polygon address,
    /// whether its clone is there or that address is empty: the frozen check runs before the code
    /// check.
    function testUnrecordedNetworkIsRefusedAsUnfrozenAtTheReleaseDerivedAddress() external {
        DeploySuite[] memory suites = onlyFirstRecordedNetworkSuites(declaration().released[0]);
        CloneNetworks memory release = abi.decode(LibRainDeployCloneMechanism.payload(suites[0]), (CloneNetworks));
        assertEq(release.networks.length, 1);
        assertEq(release.networks[0].chainId, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        CloneDeploy memory candidate = upgradedPerNetworkClone();
        assertNotEq(candidate.factory, release.factory);
        assertNotEq(candidate.implementation, release.implementation);
        assertNotEq(candidate.salt, release.salt);

        address polygonAddress = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertNotEq(polygonAddress, upgradedPerNetworkCloneAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID));
        assertEq(upgradedPerNetworkCloneAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID).code.length, 0);
        assertEq(candidate.implementation.code.length, 0);
        assertEq(candidate.factory.code.length, 0);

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
}
