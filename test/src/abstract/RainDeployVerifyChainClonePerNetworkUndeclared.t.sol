// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "rain-deploy-0.1.61/src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {
    PerNetworkCloneDeploys,
    etchPerNetworkCloneRelease,
    perNetworkCloneLayers,
    perNetworkCloneReleased
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {LocalForkBroadcast} from "../../abstract/LocalForkBroadcast.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

/// @title RainDeployVerifyChainClonePerNetworkUndeclaredTest
/// @notice A repo verified on a network its per-network clone release has no entry for.
contract RainDeployVerifyChainClonePerNetworkUndeclaredTest is
    PerNetworkCloneDeploys,
    RainDeployVerifyChain,
    LocalForkBroadcast
{
    /// Base's chain id, as a fact of the world.
    uint256 constant BASE_CHAIN_ID = 8453;

    /// Whether Base, which the clone has no entry for, is a declared network.
    bool internal sIncludeBase;

    /// Puts the release's dependencies, and its clone at its address for each network, on every
    /// fork.
    function setUp() external {
        DeployDeclaration memory d = declaration();
        etchPerNetworkCloneRelease(vm, d, d.released[0], deployedAddresses(d, d.released[0]));
    }

    function declaration()
        internal
        view
        override(PerNetworkCloneDeploys, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = perNetworkCloneLayers();
        string[] memory networks = new string[](sIncludeBase ? 3 : 2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        if (sIncludeBase) {
            networks[2] = LibRainDeploy.BASE;
        }
        LibRainDeployDeclaration.setNetworks(d, networks);
        LibRainDeployDeclaration.addReleased(d, perNetworkCloneReleased());
        return d;
    }

    /// The broadcast refuses the network the release has no entry for as undeclared, and has forked nothing when it
    /// does.
    function testUndeclaredNetworkIsRefusedBeforeAnyFork() external {
        DeploySuite memory release = declaration().released[0];
        string[] memory networks = new string[](3);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        networks[2] = LibRainDeploy.BASE;
        sIncludeBase = true;
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.CloneNetworkUndeclared.selector, BASE_CHAIN_ID));
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(release), networks);
    }
}
