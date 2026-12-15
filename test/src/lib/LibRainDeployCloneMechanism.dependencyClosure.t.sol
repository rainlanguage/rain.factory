// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.61/src/lib/LibLazyBytes.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DependencyCycle,
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.61/src/lib/LibRainDeployZoltuMechanism.sol";
import {CloneDeploy, CloneParams, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibLocalDeployContexts} from "../../lib/LibLocalDeployContexts.sol";
import {
    exampleCloneDependencies,
    exampleCloneFactory,
    exampleCloneImplementation,
    exampleCloneNetworkDependencies
} from "../../abstract/ExampleCloneDeploys.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    perNetworkClone,
    perNetworkCloneChainIds,
    perNetworkCloneInitData,
    perNetworkCloneNetworks
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockCloneable} from "../../concrete/MockCloneable.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {MockDeployableV2} from "../../concrete/MockDeployableV2.sol";
import {LibSuiteIndexPointers} from "../../lib/LibSuiteIndexPointers.sol";

/// @title LibRainDeployCloneMechanismDependencyClosureTest
/// @notice A clone's local deploys etch its dependencies' own dependencies through the caller's index, and refuse a
/// closure reaching the clone.
contract LibRainDeployCloneMechanismDependencyClosureTest is Test {
    using LibSuiteIndexPointers for DeploySuite[];
    using LibSuiteIndexPointers for address[][];

    bytes32 constant SALT = bytes32(uint256(11));

    function externalDeployLocally(
        EncodableDeploySuite memory suiteEncoded,
        EncodableExternalDeployment memory reachedEncoded
    ) external returns (address[] memory) {
        DeploySuite memory suite = suiteEncoded.lazy();
        ExternalDeployment memory reached = LibEncodableDeploySuite.lazy(reachedEncoded);
        return LibRainDeployCloneMechanism.deployLocally(
            implementationReaching(reached), LibRainDeployDeclaration.emptyIndex(), vm, suite
        );
    }

    function externalDeployLocallyOnChain(
        EncodableDeploySuite memory suiteEncoded,
        EncodableExternalDeployment memory reachedEncoded
    ) external {
        DeploySuite memory suite = suiteEncoded.lazy();
        ExternalDeployment memory reached = LibEncodableDeploySuite.lazy(reachedEncoded);
        LibRainDeployCloneMechanism.deployLocallyOnChain(
            LibLocalDeployContexts.onCurrentChain(
                implementationReaching(reached), LibRainDeployDeclaration.emptyIndex(), vm
            ),
            suite
        );
    }

    /// The example factory as an external deployment and the example implementation as a Zoltu release that itself
    /// depends on `reached`, an external deployment.
    function implementationReaching(ExternalDeployment memory reached)
        internal
        view
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployCloneMechanism.extend(d);
        DeployDependency[] memory implementationDependencies = new DeployDependency[](1);
        implementationDependencies[0] =
            DeployDependency({deployedAddress: reached.deployedAddress, codeHash: reached.codeHash});
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = DeploySuite({
            suite: "implementation@0_0_1",
            creationCode: LibLazyBytes.inlined(type(MockCloneable).creationCode),
            storedDeployedAddress: exampleCloneImplementation(),
            storedBytecodeHash: keccak256(type(MockCloneable).runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(type(MockCloneable).runtimeCode),
            artifactPath: "test/concrete/MockCloneable.sol:MockCloneable",
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(implementationDependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            networks: perNetworkCloneNetworks(),
            describedByMeta: LibLazyBytes.empty()
        });
        LibRainDeployDeclaration.addReleased(d, released);
        d.externalDeployments = new ExternalDeployment[](2);
        d.externalDeployments[0] = LibExternalDeployments.at(exampleCloneFactory(), type(MockCloneFactory).runtimeCode);
        d.externalDeployments[1] = reached;
        return d;
    }

    function mockDeployable() internal pure returns (ExternalDeployment memory) {
        return LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockDeployable).creationCode), type(MockDeployable).runtimeCode
        );
    }

    function oneDataSuite() internal view returns (DeploySuite memory) {
        CloneDeploy memory clone = CloneDeploy({
            suite: "one-data",
            factory: exampleCloneFactory(),
            implementation: exampleCloneImplementation(),
            data: hex"01",
            initDataPerNetwork: false,
            initData: LibRainDeployClone.noInitDataPerNetwork,
            salt: SALT,
            dependencies: exampleCloneNetworkDependencies()
        });
        DeploySuite memory suite = LibRainDeployCloneMechanism.cloneSuite(clone, new uint256[](0));
        suite.networks = perNetworkCloneNetworks();
        return suite;
    }

    function perNetworkSuite() internal view returns (DeploySuite memory) {
        DeploySuite memory suite =
            LibRainDeployCloneMechanism.cloneSuite(perNetworkClone("per-network", SALT), perNetworkCloneChainIds());
        suite.networks = perNetworkCloneNetworks();
        return suite;
    }

    function perNetworkAddress(uint256 chainId) internal pure returns (address) {
        return LibRainDeployClone.cloneDeployedAddress(
            CloneParams({
                factory: exampleCloneFactory(),
                implementation: exampleCloneImplementation(),
                data: perNetworkCloneInitData(chainId),
                salt: SALT
            })
        );
    }

    function ownAt(address deployedAddress, bytes memory runtimeCode)
        internal
        pure
        returns (ExternalDeployment memory)
    {
        return LibExternalDeployments.at(deployedAddress, runtimeCode);
    }

    function testOneDataCloneDeployLocallyEtchesItsDependenciesDependencies() external {
        DeploySuite memory suite = oneDataSuite();
        ExternalDeployment memory reached = mockDeployable();
        assertEq(reached.deployedAddress.code.length, 0);

        address[] memory deployed = this.externalDeployLocally(
            LibEncodableDeploySuite.encodable(suite), LibEncodableDeploySuite.encodable(reached)
        );
        assertEq(reached.deployedAddress.code, reached.runtimeCode.get());
        assertEq(exampleCloneFactory().code, type(MockCloneFactory).runtimeCode);
        assertEq(exampleCloneImplementation().code, type(MockCloneable).runtimeCode);
        assertEq(deployed[0].code, suite.storedRuntimeCode.get());
    }

    function testPerNetworkCloneDeployLocallyEtchesItsDependenciesDependencies() external {
        DeploySuite memory suite = perNetworkSuite();
        ExternalDeployment memory reached = mockDeployable();
        assertEq(reached.deployedAddress.code.length, 0);

        address[] memory deployed = this.externalDeployLocally(
            LibEncodableDeploySuite.encodable(suite), LibEncodableDeploySuite.encodable(reached)
        );
        assertEq(reached.deployedAddress.code, reached.runtimeCode.get());
        assertEq(deployed[0], perNetworkAddress(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID));
        assertEq(deployed[1], perNetworkAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID));
        assertEq(deployed[0].code, suite.storedRuntimeCode.get());
        assertEq(deployed[1].code, suite.storedRuntimeCode.get());
    }

    function testCloneDeployLocallyOnChainEtchesItsDependenciesDependencies() external {
        DeploySuite memory suite = perNetworkSuite();
        ExternalDeployment memory reached = mockDeployable();
        assertEq(reached.deployedAddress.code.length, 0);

        vm.chainId(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        this.externalDeployLocallyOnChain(
            LibEncodableDeploySuite.encodable(suite), LibEncodableDeploySuite.encodable(reached)
        );
        assertEq(reached.deployedAddress.code, reached.runtimeCode.get());
        assertEq(perNetworkAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID).code, suite.storedRuntimeCode.get());
    }

    function testOneDataCloneWhoseClosureReachesItIsACycle() external {
        DeploySuite memory suite = oneDataSuite();
        ExternalDeployment memory reached = ownAt(suite.storedDeployedAddress, suite.storedRuntimeCode.get());

        vm.expectRevert(abi.encodeWithSelector(DependencyCycle.selector, suite.suite));
        this.externalDeployLocally(LibEncodableDeploySuite.encodable(suite), LibEncodableDeploySuite.encodable(reached));
        vm.chainId(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        vm.expectRevert(abi.encodeWithSelector(DependencyCycle.selector, suite.suite));
        this.externalDeployLocallyOnChain(
            LibEncodableDeploySuite.encodable(suite), LibEncodableDeploySuite.encodable(reached)
        );
        assertEq(suite.storedDeployedAddress.code.length, 0);
    }

    /// Every in-play network's clone is the suite's own, not only the first.
    function testPerNetworkCloneWhoseClosureReachesAnyNetworksCloneIsACycle() external {
        DeploySuite memory suite = perNetworkSuite();
        uint256[] memory chainIds = perNetworkCloneChainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            ExternalDeployment memory reached = ownAt(perNetworkAddress(chainIds[i]), suite.storedRuntimeCode.get());
            vm.expectRevert(abi.encodeWithSelector(DependencyCycle.selector, suite.suite));
            this.externalDeployLocally(
                LibEncodableDeploySuite.encodable(suite), LibEncodableDeploySuite.encodable(reached)
            );
        }
    }

    function testCloneDeployLocallyBuildsTheCallersIndexOnce() external {
        DeployDeclaration memory d = implementationReaching(mockDeployable());
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();

        LibRainDeployCloneMechanism.deployLocally(d, index, vm, oneDataSuite());
        assertTrue(index.built);
        assertEq(index.suites.length, 1);
        uint256 builtSuites = index.suites.pointer();
        uint256 builtRecorded = index.recorded.pointer();

        LibRainDeployCloneMechanism.deployLocally(d, index, vm, perNetworkSuite());
        assertEq(index.suites.pointer(), builtSuites);
        assertEq(index.recorded.pointer(), builtRecorded);
    }

    function testCloneDeployLocallyOnChainBuildsTheCallersIndexOnce() external {
        DeployDeclaration memory d = implementationReaching(mockDeployable());
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();

        vm.chainId(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        LibRainDeployCloneMechanism.deployLocallyOnChain(
            LibLocalDeployContexts.onCurrentChain(d, index, vm), oneDataSuite()
        );
        assertTrue(index.built);
        assertEq(index.suites.length, 1);
        uint256 builtSuites = index.suites.pointer();
        uint256 builtRecorded = index.recorded.pointer();

        vm.chainId(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        LibRainDeployCloneMechanism.deployLocallyOnChain(
            LibLocalDeployContexts.onCurrentChain(d, index, vm), perNetworkSuite()
        );
        assertEq(index.suites.pointer(), builtSuites);
        assertEq(index.recorded.pointer(), builtRecorded);
    }

    function testPerNetworkCloneOnChainWhoseClosureReachesThatNetworksCloneIsACycle() external {
        DeploySuite memory suite = perNetworkSuite();
        ExternalDeployment memory reached =
            ownAt(perNetworkAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID), suite.storedRuntimeCode.get());

        vm.chainId(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        vm.expectRevert(abi.encodeWithSelector(DependencyCycle.selector, suite.suite));
        this.externalDeployLocallyOnChain(
            LibEncodableDeploySuite.encodable(suite), LibEncodableDeploySuite.encodable(reached)
        );
    }

    /// The example declaration with `MockDeployableV2` an external deployment too.
    function withPolygonOnly() internal view returns (DeployDeclaration memory) {
        DeployDeclaration memory d = implementationReaching(mockDeployable());
        ExternalDeployment[] memory externals = new ExternalDeployment[](d.externalDeployments.length + 1);
        for (uint256 i = 0; i < d.externalDeployments.length; i++) {
            externals[i] = d.externalDeployments[i];
        }
        externals[d.externalDeployments.length] = polygonOnly();
        d.externalDeployments = externals;
        return d;
    }

    function polygonOnly() internal pure returns (ExternalDeployment memory) {
        return LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockDeployableV2).creationCode), type(MockDeployableV2).runtimeCode
        );
    }

    /// `perNetworkSuite` with `polygonOnly` declared a dependency on Polygon alone.
    function perNetworkSuiteWithPolygonOnly() internal view returns (DeploySuite memory) {
        DeploySuite memory suite = perNetworkSuite();
        NetworkDependency[] memory dependencies = new NetworkDependency[](suite.dependencies.get().length + 1);
        for (uint256 i = 0; i < suite.dependencies.get().length; i++) {
            dependencies[i] = suite.dependencies.get()[i];
        }
        string[] memory polygon = new string[](1);
        polygon[0] = LibRainDeploy.POLYGON;
        dependencies[suite.dependencies.get().length] = NetworkDependency({
            networks: polygon,
            dependency: DeployDependency({
                deployedAddress: polygonOnly().deployedAddress, codeHash: polygonOnly().codeHash
            })
        });
        suite.dependencies = LibLazyBytes.inlined(dependencies);
        return suite;
    }

    function testCloneDeployLocallyOnChainEtchesOnlyThatNetworksDependencies() external {
        DeployDeclaration memory d = withPolygonOnly();
        DeploySuite memory suite = perNetworkSuiteWithPolygonOnly();

        vm.chainId(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        LibRainDeployCloneMechanism.deployLocallyOnChain(
            LibLocalDeployContexts.onCurrentChain(d, LibRainDeployDeclaration.emptyIndex(), vm), suite
        );
        assertEq(perNetworkAddress(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID).code, suite.storedRuntimeCode.get());
        assertEq(polygonOnly().deployedAddress.code.length, 0);

        vm.chainId(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        LibRainDeployCloneMechanism.deployLocallyOnChain(
            LibLocalDeployContexts.onCurrentChain(d, LibRainDeployDeclaration.emptyIndex(), vm), suite
        );
        assertEq(polygonOnly().deployedAddress.code, polygonOnly().runtimeCode.get());
    }

    function testCloneDeployLocallyOnNetworkEtchesOnlyThatNetworksDependencies() external {
        DeployDeclaration memory d = withPolygonOnly();
        DeploySuite memory suite = perNetworkSuiteWithPolygonOnly();

        address deployed = LibRainDeployCloneMechanism.deployLocallyOnNetwork(
            LocalDeployContext({
                d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.ARBITRUM_ONE
            }),
            suite
        );
        assertEq(deployed, perNetworkAddress(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID));
        assertEq(deployed.code, suite.storedRuntimeCode.get());
        assertEq(polygonOnly().deployedAddress.code.length, 0);

        deployed = LibRainDeployCloneMechanism.deployLocallyOnNetwork(
            LocalDeployContext({
                d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.POLYGON
            }),
            suite
        );
        assertEq(deployed, perNetworkAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID));
        assertEq(polygonOnly().deployedAddress.code, polygonOnly().runtimeCode.get());
    }

    function deployLocallyOnNetwork(DeploySuite memory suite, string memory network) internal returns (address) {
        return LibRainDeployCloneMechanism.deployLocallyOnNetwork(
            LocalDeployContext({
                d: withPolygonOnly(), index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: network
            }),
            suite
        );
    }

    function testCloneDeployLocallyOnAnUndeclaredNetworkDeploysNothing() external {
        DeploySuite memory oneData = oneDataSuite();
        DeploySuite memory perNetwork = perNetworkSuiteWithPolygonOnly();

        assertEq(deployLocallyOnNetwork(oneData, LibRainDeploy.BASE), address(0));
        assertEq(deployLocallyOnNetwork(oneData, "not-a-network"), address(0));
        assertEq(deployLocallyOnNetwork(oneData, ""), address(0));
        assertEq(deployLocallyOnNetwork(perNetwork, LibRainDeploy.BASE), address(0));
        assertEq(deployLocallyOnNetwork(perNetwork, "not-a-network"), address(0));

        assertEq(oneData.storedDeployedAddress.code.length, 0);
        assertEq(perNetworkAddress(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID).code.length, 0);
        assertEq(perNetworkAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID).code.length, 0);
        assertEq(exampleCloneFactory().code.length, 0);
        assertEq(exampleCloneImplementation().code.length, 0);
        assertEq(polygonOnly().deployedAddress.code.length, 0);
    }
}
