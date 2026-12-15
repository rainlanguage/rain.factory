// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.61/src/lib/LibLazyBytes.sol";

import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {NoDerivedDeployment} from "rain-deploy-0.1.61/src/abstract/RainDeployVerifyBase.sol";
import {DerivedDeploy, LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {ChainBeacon} from "../../../src/lib/LibRainDeployBeacon.sol";
import {LibRainDeployBeaconResolution} from "../../../src/lib/LibRainDeployBeaconResolution.sol";
import {CLONE_ARTIFACT_PATH, CloneNetworks, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {CLONE_PER_NETWORK_MECHANISM} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockChainGatedCloneable, MockChainGatedCloneableWrongChain} from "../../concrete/MockChainGatedCloneable.sol";
import {LibBeaconDeclarations} from "../../lib/LibBeaconDeclarations.sol";
import {BeaconVerifyFixture} from "../../abstract/BeaconVerifyFixture.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title LibRainDeployBeaconResolutionChainGatedPerNetworkCloneTest
/// @notice A per-network clone suite whose clones initialize only under their own network's chain id derives every
/// network and resolves as a beacon on each.
contract LibRainDeployBeaconResolutionChainGatedPerNetworkCloneTest is BeaconVerifyFixture {
    using LibBeaconDeclarations for ChainBeacon[];

    function chainGatedClones(bytes memory baseData) internal pure returns (CloneNetworks memory) {
        CloneNetworks memory clones = CloneNetworks({
            factory: LibRainDeploy.zoltuAddress(type(MockCloneFactory).creationCode),
            implementation: LibRainDeploy.zoltuAddress(type(MockChainGatedCloneable).creationCode),
            salt: bytes32(uint256(7)),
            networks: new ChainDeploy[](2)
        });
        clones.networks[0] =
            ChainDeploy({chainId: 42161, data: abi.encode(uint256(42161)), deployedAddress: address(0)});
        clones.networks[1] = ChainDeploy({chainId: 8453, data: baseData, deployedAddress: address(0)});
        return clones;
    }

    function chainGatedSuite() internal pure returns (DeploySuite memory) {
        return chainGatedSuite(chainGatedClones(abi.encode(uint256(8453))));
    }

    function chainGatedExternalDeployments() internal pure returns (ExternalDeployment[] memory) {
        CloneNetworks memory clones = chainGatedClones("");
        ExternalDeployment[] memory deployments = new ExternalDeployment[](2);
        deployments[0] = LibExternalDeployments.at(clones.factory, type(MockCloneFactory).runtimeCode);
        deployments[1] = LibExternalDeployments.at(clones.implementation, type(MockChainGatedCloneable).runtimeCode);
        return deployments;
    }

    /// `chainGatedExternalDeployments` as dependencies.
    function chainGatedDependencies() internal pure returns (DeployDependency[] memory) {
        return LibExternalDeployments.dependencies(chainGatedExternalDeployments());
    }

    function chainGatedSuite(CloneNetworks memory clones) internal pure returns (DeploySuite memory) {
        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.BASE;
        bytes memory runtimeCode = LibRainDeployClone.cloneRuntimeCode(clones.implementation);
        return DeploySuite({
            suite: "chain-gated-clone-beacon@0_0_1",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(clones.implementation)),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(runtimeCode),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(chainGatedDependencies(), LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, abi.encode(clones))),
            networks: networks,
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function releasedSuites() internal pure override returns (DeploySuite[] memory) {
        DeploySuite[] memory fixture = super.releasedSuites();
        DeploySuite[] memory released = new DeploySuite[](fixture.length + 1);
        for (uint256 i = 0; i < fixture.length; i++) {
            released[i] = fixture[i];
        }
        released[fixture.length] = chainGatedSuite();
        return released;
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d = super.declaration();
        LibExternalDeployments.add(d, chainGatedExternalDeployments());
        return d;
    }

    function externalResolvedCount(SupportedNetwork[] memory networks) external returns (uint256) {
        return LibRainDeployBeaconResolution.resolveBeacons(declaration(), networks).length;
    }

    function externalDeriveDeployment(EncodableDeploySuite memory suiteEncoded)
        external
        returns (DerivedDeploy memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return
            LibRainDeployBeaconResolution.deriveDeployment(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function testChainGatedPerNetworkCloneBeaconSuiteResolvesOnArbitrum() external {
        sBeacons.declare(42161, bySuite("chain-gated-clone-beacon@0_0_1", address(0)));
        assertEq(this.externalResolvedCount(arbitrum()), 1);
    }

    function testChainGatedPerNetworkCloneBeaconSuiteResolvesOnBase() external {
        sBeacons.declare(8453, bySuite("chain-gated-clone-beacon@0_0_1", address(0)));
        assertEq(this.externalResolvedCount(networksNamed(LibRainDeploy.BASE, "")), 1);
    }

    function testChainGatedPerNetworkCloneSuiteDerivesEveryNetwork() external {
        CloneNetworks memory clones = chainGatedClones(abi.encode(uint256(8453)));
        DeploySuite memory suite = chainGatedSuite(clones);
        address arbitrumClone =
            LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, 0));
        address baseClone = LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, 1));
        assertNotEq(arbitrumClone, baseClone);
        uint256 chainId = block.chainid;

        DerivedDeploy memory derived = this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(suite));

        assertEq(derived.suite, suite.suite);
        assertEq(derived.deployedAddresses.length, 2);
        assertEq(derived.deployedAddresses[0], arbitrumClone);
        assertEq(derived.deployedAddresses[1], baseClone);
        assertEq(derived.bytecodeHashes[0], keccak256(suite.storedRuntimeCode.get()));
        assertEq(block.chainid, chainId);
        assertEq(arbitrumClone.code.length, 0);
        assertEq(baseClone.code.length, 0);
    }

    function testPerNetworkCloneSuiteSharingAnAddressIsRefusedByTheSharingNetworksInit() external {
        CloneNetworks memory clones = chainGatedClones(abi.encode(uint256(42161)));
        assertEq(
            LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, 0)),
            LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, 1))
        );
        DeploySuite memory suite = chainGatedSuite(clones);
        vm.expectRevert(abi.encodeWithSelector(MockChainGatedCloneableWrongChain.selector, 42161, 8453));
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(suite));
    }

    function testPerNetworkCloneSuiteRefusedByALaterNetworksInitIsRefused() external {
        DeploySuite memory suite = chainGatedSuite(chainGatedClones(abi.encode(uint256(42161), uint256(8453))));
        vm.expectRevert(abi.encodeWithSelector(MockChainGatedCloneableWrongChain.selector, 42161, 8453));
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(suite));
    }

    function baseOnlyClones() internal pure returns (CloneNetworks memory) {
        CloneNetworks memory clones = chainGatedClones("");
        clones.networks = new ChainDeploy[](1);
        clones.networks[0] = ChainDeploy({chainId: 8453, data: abi.encode(uint256(8453)), deployedAddress: address(0)});
        return clones;
    }

    function testDerivationSkipsALeadingNetworkTheSuiteRecordsNoCloneOn() external {
        CloneNetworks memory clones = baseOnlyClones();
        DeploySuite memory suite = chainGatedSuite(clones);
        address baseClone = LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, 0));

        DerivedDeploy memory derived = this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(suite));

        assertEq(derived.deployedAddresses.length, 2);
        assertEq(derived.deployedAddresses[0], address(0));
        assertEq(derived.deployedAddresses[1], baseClone);
        assertEq(derived.bytecodeHashes[1], keccak256(suite.storedRuntimeCode.get()));
    }

    function testDerivationRecordingNoCloneOnAnyOfItsNetworksIsRefused() external {
        DeploySuite memory suite = chainGatedSuite(baseOnlyClones());
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        vm.expectRevert(abi.encodeWithSelector(NoDerivedDeployment.selector, suite.suite));
        this.externalDeriveDeployment(LibEncodableDeploySuite.encodable(suite));
    }
}
