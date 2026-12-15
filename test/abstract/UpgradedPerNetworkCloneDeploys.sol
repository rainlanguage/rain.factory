// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {
    DeployDeclaration,
    ExternalDeployment,
    RainDeploySuitesBase
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {LibCloneReleases} from "../lib/LibCloneReleases.sol";
import {CloneDeploy, CloneParams, LibRainDeployClone} from "../../src/lib/LibRainDeployClone.sol";
import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {MockCloneFactory} from "../concrete/MockCloneFactory.sol";
import {MockCloneableV2} from "../concrete/MockCloneableV2.sol";
import {perNetworkCloneInitData, perNetworkCloneLayers, perNetworkCloneReleased} from "./PerNetworkCloneDeploys.sol";
import {LibExternalDeployments} from "../lib/LibExternalDeployments.sol";

/// The factory the upgraded release clones through.
/// @return The factory address.
function upgradedCloneFactory() pure returns (address) {
    return address(uint160(uint256(keccak256("rain.deploy.test.upgraded-clone-factory"))));
}

/// The implementation the upgraded release clones.
/// @return The implementation address.
function upgradedCloneImplementation() pure returns (address) {
    return LibRainDeploy.zoltuAddress(type(MockCloneableV2).creationCode);
}

/// The upgraded release's dependencies.
/// @return The dependencies.
function upgradedCloneExternalDeployments() pure returns (ExternalDeployment[] memory) {
    ExternalDeployment[] memory deployments = new ExternalDeployment[](2);
    deployments[0] = LibExternalDeployments.at(upgradedCloneFactory(), type(MockCloneFactory).runtimeCode);
    deployments[1] = LibExternalDeployments.at(upgradedCloneImplementation(), type(MockCloneableV2).runtimeCode);
    return deployments;
}

/// `upgradedCloneExternalDeployments` as dependencies.
function upgradedCloneDependencies() pure returns (DeployDependency[] memory) {
    return LibExternalDeployments.dependencies(upgradedCloneExternalDeployments());
}

/// The `per-network-clone` release after it moved to the upgraded factory and implementation,
/// with the same per-network init data and its own salt.
/// @return The release's clone declaration.
function upgradedPerNetworkClone() pure returns (CloneDeploy memory) {
    return CloneDeploy({
        suite: "per-network-clone",
        factory: upgradedCloneFactory(),
        implementation: upgradedCloneImplementation(),
        data: "",
        initDataPerNetwork: true,
        initData: perNetworkCloneInitData,
        salt: bytes32(uint256(4)),
        dependencies: LibRainDeploy.onNetworks(upgradedCloneDependencies(), LibRainDeploy.supportedNetworks())
    });
}

/// Where the upgraded release's factory, implementation and salt put a clone initialized with a
/// network's init data.
/// @param chainId The network's chain id.
/// @return The clone address.
function upgradedPerNetworkCloneAddress(uint256 chainId) pure returns (address) {
    CloneDeploy memory release = upgradedPerNetworkClone();
    return LibRainDeployClone.cloneDeployedAddress(
        CloneParams({
            factory: release.factory,
            implementation: release.implementation,
            data: perNetworkCloneInitData(chainId),
            salt: release.salt
        })
    );
}

/// @title UpgradedPerNetworkCloneDeploys
/// @notice `PerNetworkCloneDeploys` with a `per-network-clone` release on another factory and implementation
/// cut since `0_0_1`.
abstract contract UpgradedPerNetworkCloneDeploys is RainDeploySuitesBase {
    function declaration() internal view virtual override returns (DeployDeclaration memory) {
        DeployDeclaration memory d = perNetworkCloneLayers();
        LibRainDeployDeclaration.addReleased(d, perNetworkCloneReleased());
        CloneDeploy[] memory clones = new CloneDeploy[](1);
        clones[0] = upgradedPerNetworkClone();
        LibCloneReleases.addClones(d, clones);
        return d;
    }
}
