// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {RainDeployBroadcast} from "rain-deploy-0.1.62/src/abstract/RainDeployBroadcast.sol";
import {ExternalDeploySuites} from "./ExternalDeploySuites.sol";
import {EncodableDeploySuite} from "../lib/LibEncodableDeploySuite.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {MockOriginOwned} from "../concrete/MockOriginOwned.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";

/// @title ExternalDeployBroadcast
/// @notice `RainDeployBroadcast`'s internals, exposed externally beside `ExternalDeploySuites`.
abstract contract ExternalDeployBroadcast is ExternalDeploySuites, RainDeployBroadcast {
    /// @return The networks a broadcast would go to.
    function externalDeployNetworks() external view returns (string[] memory) {
        return declaration().deployNetworks;
    }

    /// @param suite The suite to broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalBroadcastSuite(
        EncodableDeploySuite memory suite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) external returns (address[] memory, uint256[] memory) {
        return broadcastSuite(declaration(), suite.lazy(), networks, deployerPrivateKey);
    }

    /// @param forkVm The Vm to fork and broadcast with.
    /// @param suite The suite to broadcast.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalBroadcastSuite(
        Vm forkVm,
        EncodableDeploySuite memory suite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) external returns (address[] memory, uint256[] memory) {
        return broadcastSuite(declaration(), forkVm, suite.lazy(), networks, deployerPrivateKey);
    }

    /// `checkSeatsNoDeployKey` on a fresh fork of each of `networks`.
    /// @param forkVm The Vm to fork with.
    /// @param suite The suite to check.
    /// @param networks The networks to deploy on.
    /// @param deployer The deploy key's address.
    function externalCheckSeatsNoDeployKey(
        Vm forkVm,
        EncodableDeploySuite memory suite,
        string[] memory networks,
        address deployer
    ) external {
        checkSeatsNoDeployKey(
            declaration(),
            forkVm,
            suite.lazy(),
            LibRainDeploy.declaredNetworkConfigs(networks),
            LibRainDeploy.createForks(forkVm, networks),
            deployer
        );
    }

    /// @param forkVm The Vm to fork with.
    /// @param suite The suite to check.
    /// @param networks The networks to deploy on.
    /// @param deployer The deploy key's address.
    /// @return The origin of a contract this deploy creates once the check returns.
    function externalCheckSeatsNoDeployKeyThenOrigin(
        Vm forkVm,
        EncodableDeploySuite memory suite,
        string[] memory networks,
        address deployer
    ) external returns (address) {
        checkSeatsNoDeployKey(
            declaration(),
            forkVm,
            suite.lazy(),
            LibRainDeploy.declaredNetworkConfigs(networks),
            LibRainDeploy.createForks(forkVm, networks),
            deployer
        );
        return new MockOriginOwned().owner();
    }

    /// @param forkVm The Vm to fork and broadcast with.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The key to broadcast as.
    /// @param frozen The release with its recorded networks.
    /// @return Where the suite is on each network.
    /// @return The fork each network was deployed on.
    function externalDeployAndBroadcast(
        Vm forkVm,
        string[] memory networks,
        uint256 deployerPrivateKey,
        EncodableDeploySuite memory frozen
    ) external returns (address[] memory, uint256[] memory) {
        return deployAndBroadcast(declaration(), forkVm, networks, deployerPrivateKey, frozen.lazy());
    }
}
