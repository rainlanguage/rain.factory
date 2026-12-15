// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.61/src/lib/LibRainDeployZoltuMechanism.sol";
import {LibRainDeployCloneMechanism} from "../../src/lib/LibRainDeployCloneMechanism.sol";
import {exampleCloneExternalDeployments} from "../abstract/ExampleCloneDeploys.sol";
import {ExternalDeployBroadcast} from "../abstract/ExternalDeployBroadcast.sol";
import {perNetworkCloneNetworks, perNetworkCloneReleased} from "../abstract/PerNetworkCloneDeploys.sol";
import {LibExternalDeployments} from "../lib/LibExternalDeployments.sol";

/// @title WideReleasePerNetworkCloneDeploy
/// @notice A broadcast whose per-network release declares Arbitrum One and Polygon while the repo supports Arbitrum
/// One alone.
contract WideReleasePerNetworkCloneDeploy is ExternalDeployBroadcast {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        LibRainDeployDeclaration.setNetworks(d, networks);
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployCloneMechanism.extend(d);
        LibExternalDeployments.add(d, exampleCloneExternalDeployments());
        DeploySuite[] memory released = perNetworkCloneReleased();
        released[0].networks = perNetworkCloneNetworks();
        LibRainDeployDeclaration.addReleased(d, released);
        return d;
    }
}
