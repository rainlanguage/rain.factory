// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DeployDeclaration,
    DeploySuite,
    ExternalDeployment
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.61/src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "rain-deploy-0.1.61/src/generated/LibConfigRegistryDeploy.sol";
import {RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE} from "rain-deploy-0.1.61/src/generated/0_1_54/ConfigRegistry.sol";
import {CloneDeploy, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibLocalDeployContexts} from "../../lib/LibLocalDeployContexts.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockRegistryReadingCloneable} from "../../concrete/MockRegistryReadingCloneable.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title LibRainDeployCloneMechanismConfigRegistryReadTest
/// @notice A clone whose `initialize` reads the deployed `ConfigRegistry` deploys holding the network's binding.
contract LibRainDeployCloneMechanismConfigRegistryReadTest is Test {
    address constant AUTHORITY =
        address(uint160(uint256(keccak256("rain.factory.test.config-registry-read.authority"))));
    bytes32 constant NAME = keccak256("rain.factory.test.config-registry-read.name");
    address constant REGISTRY = LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS;
    /// The block at which `ConfigRegistry` first has its code on Arbitrum One.
    uint256 constant CONFIG_REGISTRY_ARBITRUM_ONE_DEPLOY_BLOCK = 519115682;

    function externalDeployLocally(EncodableDeploySuite memory suiteEncoded) external returns (address[] memory) {
        DeploySuite memory suite = suiteEncoded.lazy();
        return
            LibRainDeployCloneMechanism.deployLocally(declaration(), LibRainDeployDeclaration.emptyIndex(), vm, suite);
    }

    function externalDeployLocallyOnChain(EncodableDeploySuite memory suiteEncoded) external {
        DeploySuite memory suite = suiteEncoded.lazy();
        LibRainDeployCloneMechanism.deployLocallyOnChain(
            LibLocalDeployContexts.onCurrentChain(declaration(), LibRainDeployDeclaration.emptyIndex(), vm), suite
        );
    }

    function declaration() internal pure returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibExternalDeployments.add(d, registryReadingExternalDeployments());
        return d;
    }

    /// @return The clone's factory, its implementation and the registry.
    function registryReadingExternalDeployments() internal pure returns (ExternalDeployment[] memory) {
        ExternalDeployment[] memory deployments = new ExternalDeployment[](3);
        deployments[0] = LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockCloneFactory).creationCode), type(MockCloneFactory).runtimeCode
        );
        deployments[1] = LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockRegistryReadingCloneable).creationCode),
            type(MockRegistryReadingCloneable).runtimeCode
        );
        deployments[2] = LibExternalDeployments.at(REGISTRY, CONFIG_REGISTRY_RUNTIME_CODE);
        return deployments;
    }

    /// `registryReadingExternalDeployments` as dependencies.
    function registryReadingDependencies() internal pure returns (DeployDependency[] memory) {
        return LibExternalDeployments.dependencies(registryReadingExternalDeployments());
    }

    /// A clone of `MockRegistryReadingCloneable` on Arbitrum One reading `NAME` from the deployed `ConfigRegistry`,
    /// declaring `registryReadingDependencies()`.
    function registryReadingSuite() internal view returns (DeploySuite memory) {
        DeployDependency[] memory dependencies = registryReadingDependencies();
        address factory = dependencies[0].deployedAddress;
        address implementation = dependencies[1].deployedAddress;
        CloneDeploy memory clone = CloneDeploy({
            suite: "config-registry-read",
            factory: factory,
            implementation: implementation,
            data: abi.encode(REGISTRY, AUTHORITY, NAME),
            initDataPerNetwork: false,
            initData: LibRainDeployClone.noInitDataPerNetwork,
            salt: bytes32(uint256(7)),
            dependencies: LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
        });
        DeploySuite memory suite = LibRainDeployCloneMechanism.cloneSuite(clone, new uint256[](0));
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        suite.networks = networks;
        return suite;
    }

    /// On the Arbitrum One fork the clone reading the deployed `ConfigRegistry` deploys holding Arbitrum One's
    /// binding, locally and on its chain alone.
    function testCloneInitializeReadingTheDeployedRegistryOnItsForkDeploys() external {
        vm.createSelectFork(LibRainDeploy.ARBITRUM_ONE, CONFIG_REGISTRY_ARBITRUM_ONE_DEPLOY_BLOCK);
        vm.prank(AUTHORITY);
        IConfigRegistryV5(REGISTRY).registerV5(AUTHORITY, NAME, "bytes", "arbitrum binding", "");
        DeploySuite memory suite = registryReadingSuite();

        uint256 snapshotId = vm.snapshotState();
        address[] memory deployed = this.externalDeployLocally(LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed.length, 1);
        assertEq(deployed[0], suite.storedDeployedAddress);
        assertEq(MockRegistryReadingCloneable(deployed[0]).sValue(), "arbitrum binding");
        assertTrue(vm.revertToStateAndDelete(snapshotId));

        this.externalDeployLocallyOnChain(LibEncodableDeploySuite.encodable(suite));
        assertEq(suite.storedDeployedAddress.code, suite.storedRuntimeCode.get());
        assertEq(MockRegistryReadingCloneable(suite.storedDeployedAddress).sValue(), "arbitrum binding");
    }
}
