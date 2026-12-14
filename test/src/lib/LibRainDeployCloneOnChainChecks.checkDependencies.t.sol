// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {CloneDeploy, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibRainDeployCloneOnChainChecks} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {
    exampleCloneDependencies,
    exampleCloneFactory,
    exampleCloneImplementation
} from "../../abstract/ExampleCloneDeploys.sol";
import {perNetworkCloneNetworks} from "../../abstract/PerNetworkCloneDeploys.sol";

/// @title LibRainDeployCloneOnChainChecksCheckDependenciesTest
/// @notice `checkDependencies` requires what a suite deploys on a network among that network's dependencies only.
contract LibRainDeployCloneOnChainChecksCheckDependenciesTest is Test {
    function externalCheckDependencies(EncodableDeploySuite memory suiteEncoded, string memory network, uint256 chainId)
        external
        pure
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        LibRainDeployCloneOnChainChecks.checkDependencies(suite, network, chainId);
    }

    /// The example one-data clone on Arbitrum One and Polygon, its factory declared on both and its implementation
    /// on Arbitrum One alone.
    function implementationOnArbitrumOnly() internal view returns (DeploySuite memory) {
        string[] memory arbitrumOne = new string[](1);
        arbitrumOne[0] = LibRainDeploy.ARBITRUM_ONE;
        NetworkDependency[] memory dependencies = new NetworkDependency[](2);
        dependencies[0] =
            NetworkDependency({networks: perNetworkCloneNetworks(), dependency: exampleCloneDependencies()[0]});
        dependencies[1] = NetworkDependency({networks: arbitrumOne, dependency: exampleCloneDependencies()[1]});
        DeploySuite memory suite = LibRainDeployCloneMechanism.cloneSuite(
            CloneDeploy({
                suite: "one-data",
                factory: exampleCloneFactory(),
                implementation: exampleCloneImplementation(),
                data: hex"01",
                initDataPerNetwork: false,
                initData: LibRainDeployClone.noInitDataPerNetwork,
                salt: bytes32(uint256(1)),
                dependencies: dependencies
            }),
            new uint256[](0)
        );
        suite.networks = perNetworkCloneNetworks();
        return suite;
    }

    function testOneDataCloneDependencyDeclaredOnOneNetworkPassesThereOnly() external {
        DeploySuite memory suite = implementationOnArbitrumOnly();
        assertEq(exampleCloneDependencies()[0].deployedAddress, exampleCloneFactory());
        assertEq(exampleCloneDependencies()[1].deployedAddress, exampleCloneImplementation());

        this.externalCheckDependencies(LibEncodableDeploySuite.encodable(suite), LibRainDeploy.ARBITRUM_ONE, 42161);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckDependencies(LibEncodableDeploySuite.encodable(suite), LibRainDeploy.POLYGON, 137);
    }
}
