// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDeclaration} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.60/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.60/src/lib/LibRainDeployZoltuMechanism.sol";
import {CloneDeploy} from "../../src/lib/LibRainDeployClone.sol";
import {LibRainDeployCloneMechanism} from "../../src/lib/LibRainDeployCloneMechanism.sol";
import {ExternalDeployBroadcast} from "../abstract/ExternalDeployBroadcast.sol";
import {LibCloneReleases} from "../lib/LibCloneReleases.sol";
import {LibExternalDeployments} from "../lib/LibExternalDeployments.sol";
import {EncodableExternalDeployment} from "../lib/LibEncodableDeploySuite.sol";
import {MockCloneFactory} from "./MockCloneFactory.sol";
import {MockOriginOwnedCloneable} from "./MockOriginOwnedCloneable.sol";

/// The `origin-owned-clone` factory and implementation, each a declared dependency.
/// @return The factory.
/// @return The implementation.
/// @return The factory and the implementation as dependencies, in that order.
function originOwnedCloneSetup() pure returns (address, address, DeployDependency[] memory) {
    address factory = LibRainDeploy.zoltuAddress(type(MockCloneFactory).creationCode);
    address implementation = LibRainDeploy.zoltuAddress(type(MockOriginOwnedCloneable).creationCode);
    DeployDependency[] memory dependencies = new DeployDependency[](2);
    dependencies[0] = DeployDependency({deployedAddress: factory, codeHash: keccak256(type(MockCloneFactory).runtimeCode)});
    dependencies[1] =
        DeployDependency({deployedAddress: implementation, codeHash: keccak256(type(MockOriginOwnedCloneable).runtimeCode)});
    return (factory, implementation, dependencies);
}

/// The init data of the `origin-owned-clone` release: Base's clone seats its initialization's origin, every
/// other network's seats `0xB0B`.
/// @param chainId The network's chain id.
/// @return The init data on that network.
function originOwnedCloneInitData(uint256 chainId) pure returns (bytes memory) {
    return abi.encode(chainId == 8453 ? address(0) : address(0xB0B));
}

/// @return Arbitrum One then Base: the networks the `origin-owned-clone` repo supports.
function originOwnedCloneNetworks() pure returns (string[] memory) {
    string[] memory networks = new string[](2);
    networks[0] = LibRainDeploy.ARBITRUM_ONE;
    networks[1] = LibRainDeploy.BASE;
    return networks;
}

/// @return The `origin-owned-clone` declaration it is released from.
function originOwnedCloneDeploys() pure returns (CloneDeploy[] memory) {
    (address factory, address implementation, DeployDependency[] memory dependencies) = originOwnedCloneSetup();
    CloneDeploy[] memory clones = new CloneDeploy[](1);
    clones[0] = CloneDeploy({
        suite: "origin-owned-clone",
        factory: factory,
        implementation: implementation,
        data: "",
        initDataPerNetwork: true,
        initData: originOwnedCloneInitData,
        salt: bytes32(uint256(7)),
        dependencies: LibRainDeploy.onNetworks(dependencies, originOwnedCloneNetworks())
    });
    return clones;
}

/// @title OriginOwnedCloneDeploy
/// @notice A per-network clone repo on Arbitrum One and Base whose release's Base clone seats the deploy key,
/// with `broadcastSuite` exposed, also declaring each external deployment its caller adds.
contract OriginOwnedCloneDeploy is ExternalDeployBroadcast {
    EncodableExternalDeployment[] internal sExternalDeployments;

    /// Declares `deployment` an external deployment of every later `declaration()`.
    function addExternalDeployment(EncodableExternalDeployment memory deployment) external {
        sExternalDeployments.push(deployment);
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, originOwnedCloneNetworks());
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployCloneMechanism.extend(d);
        (,, DeployDependency[] memory dependencies) = originOwnedCloneSetup();
        LibExternalDeployments.add(d, dependencies);
        LibExternalDeployments.add(d, sExternalDeployments);
        LibCloneReleases.addClones(d, originOwnedCloneDeploys());
        return d;
    }
}
