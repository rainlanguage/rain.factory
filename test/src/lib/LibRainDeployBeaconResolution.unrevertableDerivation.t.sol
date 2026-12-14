// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {DeploySuite, DerivationSnapshotRevertFailed} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {DerivedDeploy, LibRainDeploy} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.60/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployBeaconResolution} from "../../../src/lib/LibRainDeployBeaconResolution.sol";
import {MockSnapshotDeletingCreation} from "../../concrete/MockSnapshotDeletingCreation.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";
import {BeaconVerifyFixture} from "../../abstract/BeaconVerifyFixture.sol";

/// @title LibRainDeployBeaconResolutionUnrevertableDerivationTest
/// @notice A derivation whose state cannot be reverted is refused rather than left in place.
contract LibRainDeployBeaconResolutionUnrevertableDerivationTest is BeaconVerifyFixture {
    function externalDeriveDeployment(EncodableDeploySuite memory suiteEncoded)
        external
        returns (DerivedDeploy memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return
            LibRainDeployBeaconResolution.deriveDeployment(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function testDerivationThatCannotBeRevertedIsRefused() external {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(
            "snapshot-deleting@0_0_1",
            type(MockSnapshotDeletingCreation).creationCode,
            type(MockSnapshotDeletingCreation).runtimeCode,
            "test/concrete/MockSnapshotDeletingCreation.sol:MockSnapshotDeletingCreation"
        );
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        uint256 derivationSnapshotId = vm.snapshotState() + 1;
        vm.expectRevert(
            abi.encodeWithSelector(
                DerivationSnapshotRevertFailed.selector, "snapshot-deleting@0_0_1", derivationSnapshotId
            )
        );
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(suite));
    }
}
