// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.60/src/lib/LibRainDeployDeclaration.sol";
import {CLONE_ARTIFACT_PATH, CloneNetworks, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {
    CLONE_PER_NETWORK_MECHANISM,
    CloneSnapshotRevertFailed,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockSnapshotDeletingCloneable} from "../../concrete/MockSnapshotDeletingCloneable.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title LibRainDeployCloneMechanismDeployLocallyTest
/// @notice `LibRainDeployCloneMechanism.deployLocally` of a per-network clone whose networks share an address.
contract LibRainDeployCloneMechanismDeployLocallyTest is Test {
    function externalDeployLocally(EncodableDeploySuite memory suiteEncoded) external returns (address[] memory) {
        DeploySuite memory suite = suiteEncoded.lazy();
        DeployDeclaration memory d;
        LibExternalDeployments.add(d, snapshotDeletingExternalDeployments());
        return LibRainDeployCloneMechanism.deployLocally(d, LibRainDeployDeclaration.emptyIndex(), vm, suite);
    }

    function snapshotDeletingExternalDeployments() internal pure returns (ExternalDeployment[] memory) {
        ExternalDeployment[] memory deployments = new ExternalDeployment[](2);
        deployments[0] = LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockCloneFactory).creationCode), type(MockCloneFactory).runtimeCode
        );
        deployments[1] = LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockSnapshotDeletingCloneable).creationCode),
            type(MockSnapshotDeletingCloneable).runtimeCode
        );
        return deployments;
    }

    /// `snapshotDeletingExternalDeployments` as dependencies.
    function snapshotDeletingDependencies() internal pure returns (DeployDependency[] memory) {
        return LibExternalDeployments.dependencies(snapshotDeletingExternalDeployments());
    }

    function sharedSnapshotDeletingSuite() internal pure returns (DeploySuite memory) {
        DeployDependency[] memory dependencies = snapshotDeletingDependencies();
        CloneNetworks memory clones = CloneNetworks({
            factory: dependencies[0].deployedAddress,
            implementation: dependencies[1].deployedAddress,
            salt: bytes32(uint256(7)),
            networks: new ChainDeploy[](2)
        });
        clones.networks[0] = ChainDeploy({chainId: 42161, data: hex"01", deployedAddress: address(0)});
        clones.networks[1] = ChainDeploy({chainId: 8453, data: hex"01", deployedAddress: address(0)});
        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.BASE;
        bytes memory runtimeCode = LibRainDeployClone.cloneRuntimeCode(clones.implementation);
        return DeploySuite({
            suite: "snapshot-deleting-clone@0_0_1",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(clones.implementation)),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(runtimeCode),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, abi.encode(clones))),
            networks: networks,
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function testSharedNetworkDeployWhoseSnapshotCannotBeRevertedIsRefused() external {
        DeploySuite memory suite = sharedSnapshotDeletingSuite();
        uint256 sharedSnapshotId = vm.snapshotState() + 1;
        vm.expectRevert(
            abi.encodeWithSelector(
                CloneSnapshotRevertFailed.selector, "snapshot-deleting-clone@0_0_1", sharedSnapshotId
            )
        );
        this.externalDeployLocally(LibEncodableDeploySuite.encodable(suite));
    }
}
