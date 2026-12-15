// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {CloneNetworks} from "../../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy, LibRainDeployExtendedNetworks} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    BeaconSuiteNotReleased,
    LibRainDeployCloneOnChainChecks
} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    onlyFirstRecordedNetworkSuites,
    perNetworkCloneLayers,
    perNetworkCloneReleaseAddressAt,
    perNetworkCloneReleased
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {LibExtendedNetworksFixture} from "../../lib/LibExtendedNetworksFixture.sol";

/// @title LibRainDeployCloneOnChainChecksReleasedTest
/// @notice `released` returns a copy of the release as recorded, leaving `d.released` unchanged.
contract LibRainDeployCloneOnChainChecksReleasedTest is Test {
    string constant KEY = "per-network-clone@0_0_1";

    function declaration(string memory label) internal returns (DeployDeclaration memory) {
        DeployDeclaration memory d = perNetworkCloneLayers();
        d.released = onlyFirstRecordedNetworkSuites(perNetworkCloneReleased()[0]);
        LibRainDeployCloneMechanism.setExtendedNetworksRoot(
            d, LibExtendedNetworksFixture.freshRoot(vm, "fixture-lib/extended-networks", label, KEY)
        );
        return d;
    }

    function networksOf(DeploySuite memory suite) internal view returns (ChainDeploy[] memory) {
        return abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneNetworks)).networks;
    }

    function testReleasedTakesNoNetworkTheReleaseDoesNotDeclare() external {
        DeployDeclaration memory d = declaration("released-undeclared-network");
        bytes memory releasedData = d.released[0].mechanismData.get();
        DeploySuite memory copy = LibRainDeployCloneOnChainChecks.released(d, KEY);
        assertEq(copy.mechanismData.get(), releasedData);
        assertEq(networksOf(copy).length, 1);
        assertEq(d.released[0].mechanismData.get(), releasedData);
    }

    /// Records Polygon as an extended network of the release, at init data its declared clone does not use.
    function writePolygonRecord(DeployDeclaration memory d) internal returns (bytes memory) {
        bytes memory data = abi.encode(address(0xc3c3c3c3c3c3c3c3c3C3C3c3C3C3C3c3C3C3c3c3));
        ChainDeploy[] memory extended = new ChainDeploy[](1);
        extended[0] = ChainDeploy({
            chainId: PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
            data: data,
            deployedAddress: perNetworkCloneReleaseAddressAt(data)
        });
        LibRainDeployExtendedNetworks.writeExtendedNetworks(
            vm, LibRainDeployCloneMechanism.layerConfig(d).extendedNetworksRoot, KEY, extended
        );
        return data;
    }

    function testReleasedKeepsTheExtendedNetworkAddReleasedRecorded() external {
        DeployDeclaration memory d = declaration("released-extended-network");
        bytes memory data = writePolygonRecord(d);
        d.released = new DeploySuite[](0);
        LibRainDeployDeclaration.addReleased(d, onlyFirstRecordedNetworkSuites(perNetworkCloneReleased()[0]));
        ChainDeploy[] memory networks = networksOf(LibRainDeployCloneOnChainChecks.released(d, KEY));
        assertEq(networks.length, 2);
        assertEq(networks[1].chainId, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertEq(networks[1].data, data);
        assertEq(networks[1].deployedAddress, perNetworkCloneReleaseAddressAt(data));
    }

    /// `addReleased` records the release's networks once; `released` does not read the record again.
    function testReleasedDoesNotAddTheRecordedNetworks() external {
        DeployDeclaration memory d = declaration("released-no-recorded-networks");
        writePolygonRecord(d);
        ChainDeploy[] memory networks = networksOf(LibRainDeployCloneOnChainChecks.released(d, KEY));
        assertEq(networks.length, 1);
        assertNotEq(networks[0].chainId, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
    }

    function externalReleased(string memory key) external returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(
            LibRainDeployCloneOnChainChecks.released(declaration("released-unreleased-key"), key)
        );
    }

    function testReleasedRefusesAKeyNotReleased() external {
        vm.expectRevert(abi.encodeWithSelector(BeaconSuiteNotReleased.selector, "no-such-suite"));
        this.externalReleased("no-such-suite");
    }
}
