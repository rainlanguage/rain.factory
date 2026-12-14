// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../lib/LibEncodableDeploySuite.sol";

import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {BeaconProxyDeploy} from "../../src/lib/LibRainDeployBeaconProxy.sol";
import {LibRainDeployCloneMechanism} from "../../src/lib/LibRainDeployCloneMechanism.sol";
import {ExampleCloneDeploys, exampleCloneDeploys} from "../abstract/ExampleCloneDeploys.sol";
import {ExternalDeploySuites} from "../abstract/ExternalDeploySuites.sol";
import {LibBeaconProxyTest} from "../lib/LibBeaconProxyTest.sol";
import {LibCloneReleases} from "../lib/LibCloneReleases.sol";

/// @title MixedCloneBeaconProxyDeploySuites
/// @notice The example clone declaration with two beacon proxy releases added after its clones.
contract MixedCloneBeaconProxyDeploySuites is ExampleCloneDeploys, ExternalDeploySuites {
    function beaconProxyDeploys() internal pure returns (BeaconProxyDeploy[] memory) {
        BeaconProxyDeploy[] memory proxies = new BeaconProxyDeploy[](2);
        proxies[0] = LibBeaconProxyTest.example(bytes32(uint256(7)));
        proxies[1] = LibBeaconProxyTest.example(bytes32(uint256(8)));
        proxies[1].suite = "example-beacon-proxy-second-salt";
        return proxies;
    }

    function declaration()
        internal
        view
        override(ExampleCloneDeploys, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = ExampleCloneDeploys.declaration();
        LibCloneReleases.addBeaconProxies(d, beaconProxyDeploys());
        return d;
    }

    /// @return How many clones the declaration lists.
    function externalCloneDeploysLength() external pure returns (uint256) {
        return exampleCloneDeploys().length;
    }

    /// @return How many beacon proxies the declaration lists.
    function externalBeaconProxyDeploysLength() external pure returns (uint256) {
        return beaconProxyDeploys().length;
    }

    /// @param index The clone's index in the list.
    /// @return Its suite, derived on its own over the declaration's networks.
    function externalCloneDeploySuite(uint256 index) external view returns (EncodableDeploySuite memory) {
        return
            LibEncodableDeploySuite.encodable(LibRainDeployCloneMechanism.cloneSuite(
                exampleCloneDeploys()[index], LibCloneReleases.chainIds(declaration())
            )
            );
    }

    /// @param index The beacon proxy's index in the list.
    /// @return Its suite, derived on its own over the declaration's networks.
    function externalBeaconProxyDeploySuite(uint256 index) external view returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(
            LibRainDeployCloneMechanism.beaconProxySuite(
                beaconProxyDeploys()[index], LibCloneReleases.chainIds(declaration())
            )
        );
    }
}
