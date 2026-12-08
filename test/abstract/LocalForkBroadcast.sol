// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {RainDeployBroadcast} from "rain-deploy-0.1.56/src/abstract/RainDeployBroadcast.sol";
import {DeploySuite} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {LibDeploySuiteCopy} from "rain-deploy-0.1.56/src/lib/LibDeploySuiteCopy.sol";
import {LocalForkVm} from "../concrete/LocalForkVm.sol";

/// @title LocalForkBroadcast
/// @notice `deployAndBroadcast` over the inheriting declaration on `LocalForkVm` forks, declaring a copy of the suite
/// as `broadcastSuite` does.
abstract contract LocalForkBroadcast is RainDeployBroadcast {
    /// The fork cheatcodes every broadcast here runs against.
    LocalForkVm internal sForkVm = new LocalForkVm();

    /// @param suite The suite to broadcast.
    /// @param networks The networks to broadcast to.
    /// @return Where the suite is on each network.
    function externalBroadcastLocally(DeploySuite memory suite, string[] memory networks)
        external
        returns (address[] memory)
    {
        (address[] memory deployed,) = deployAndBroadcast(
            declaration(), Vm(address(sForkVm)), networks, 1, suite, LibDeploySuiteCopy.copy(suite)
        );
        return deployed;
    }
}
