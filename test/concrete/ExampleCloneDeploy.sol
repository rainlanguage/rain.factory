// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {ExampleCloneDeploys} from "../abstract/ExampleCloneDeploys.sol";
import {ExternalDeployBroadcast} from "../abstract/ExternalDeployBroadcast.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {DeployDependency} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {ChainBeacon} from "../../src/lib/LibRainDeployBeacon.sol";
import {LibRainDeployCloneMechanism} from "../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibExternalDeployments} from "../lib/LibExternalDeployments.sol";
import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../lib/LibEncodableDeploySuite.sol";

/// @title ExampleCloneDeploy
/// @notice The example clone declaration as a broadcast script, with no mechanism override and its broadcast exposed,
/// also declaring each external deployment, release and beacon its caller adds.
contract ExampleCloneDeploy is ExampleCloneDeploys, ExternalDeployBroadcast {
    EncodableExternalDeployment[] internal sExternalDeployments;

    /// The caller's added releases, abi-encoded, empty for none.
    bytes internal sReleased;

    /// The caller's declared beacons, abi-encoded, empty for none.
    bytes internal sBeacons;

    /// Declares `deployment` an external deployment of every later `declaration()`.
    function addExternalDeployment(EncodableExternalDeployment memory deployment) external {
        sExternalDeployments.push(deployment);
    }

    /// Declares `released` as further releases, and `beacons` as the clone layer's beacons, of every later
    /// `declaration()`.
    function declareBeacons(EncodableDeploySuite[] memory released, ChainBeacon[] memory beacons) external {
        sReleased = abi.encode(released);
        sBeacons = abi.encode(beacons);
    }

    function declaration()
        internal
        view
        override(ExampleCloneDeploys, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = super.declaration();
        LibExternalDeployments.add(d, sExternalDeployments);
        if (sBeacons.length != 0) {
            LibRainDeployDeclaration.addReleased(
                d, LibEncodableDeploySuite.lazy(abi.decode(sReleased, (EncodableDeploySuite[])))
            );
            LibRainDeployCloneMechanism.setBeacons(d, abi.decode(sBeacons, (ChainBeacon[])));
        }
        return d;
    }
}
