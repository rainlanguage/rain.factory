// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeployDeclaration} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {DeploySuiteIndex, LocalDeployContext} from "rain-deploy-0.1.57/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployBeaconResolution} from "../../src/lib/LibRainDeployBeaconResolution.sol";

/// @title LibLocalDeployContexts
/// @notice The local deploy contexts the tests deploy under.
library LibLocalDeployContexts {
    /// `d` deployed locally on the current chain, under the name rain-deploy's supported networks give it.
    function onCurrentChain(DeployDeclaration memory d, DeploySuiteIndex memory index, Vm vm)
        internal
        view
        returns (LocalDeployContext memory)
    {
        return LocalDeployContext({
            d: d,
            index: index,
            vm: vm,
            network: LibRainDeployBeaconResolution.networkName(LibRainDeploy.supportedNetworkConfigs(), block.chainid)
        });
    }
}
