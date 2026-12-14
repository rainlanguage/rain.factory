// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";

import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {CloneDeploy, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {
    BEACON_PROXY_MECHANISM,
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibRainDeployCloneOnChainChecks} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyDeploy
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    exampleCloneDependencies,
    exampleCloneFactory,
    exampleCloneImplementation
} from "../../abstract/ExampleCloneDeploys.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    perNetworkClone,
    perNetworkCloneChainIds,
    perNetworkCloneNetworks
} from "../../abstract/PerNetworkCloneDeploys.sol";

/// @title LibRainDeployCloneOnChainChecksCheckDeclarationDependenciesTest
/// @notice `checkDeclarationDependencies` requires every clone layer suite's dependencies on each declared network its
/// payload covers, and on no other network.
contract LibRainDeployCloneOnChainChecksCheckDeclarationDependenciesTest is Test {
    address constant REGISTRY = address(0x5E61);
    address constant AUTHORITY = address(0xA07);
    address constant BEACON = address(0xBEAC);
    bytes constant PROXY_RUNTIME_CODE = hex"60006000fd";

    function externalCheckDeclarationDependencies(EncodableDeploySuite memory suiteEncoded) external view {
        DeploySuite memory suite = suiteEncoded.lazy();
        DeployDeclaration memory d;
        d.released = new DeploySuite[](1);
        d.released[0] = suite;
        LibRainDeployCloneOnChainChecks.checkDeclarationDependencies(d);
    }

    function externalCoversChain(EncodableDeploySuite memory suiteEncoded, uint256 chainId)
        external
        view
        returns (bool)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return LibRainDeployCloneOnChainChecks.coversChain(suite, chainId);
    }

    /// `dependencies` declared on `network`.
    function on(string memory network, DeployDependency[] memory dependencies)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        string[] memory networks = new string[](1);
        networks[0] = network;
        return LibRainDeploy.onNetworks(dependencies, networks);
    }

    /// Both example clone dependencies on Arbitrum One, and the factory alone on Polygon.
    function implementationOnArbitrumOnly() internal pure returns (NetworkDependency[] memory) {
        NetworkDependency[] memory dependencies = new NetworkDependency[](2);
        dependencies[0] =
            NetworkDependency({networks: perNetworkCloneNetworks(), dependency: exampleCloneDependencies()[0]});
        dependencies[1] = on(LibRainDeploy.ARBITRUM_ONE, exampleCloneDependencies())[1];
        return dependencies;
    }

    /// The example implementation alone on both networks.
    function factoryOnNeither() internal pure returns (NetworkDependency[] memory) {
        DeployDependency[] memory implementation = new DeployDependency[](1);
        implementation[0] = exampleCloneDependencies()[1];
        return LibRainDeploy.onNetworks(implementation, perNetworkCloneNetworks());
    }

    function oneDataClone(NetworkDependency[] memory dependencies, string[] memory networks)
        internal
        view
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = LibRainDeployCloneMechanism.cloneSuite(
            CloneDeploy({
                suite: "one-data",
                factory: exampleCloneFactory(),
                implementation: exampleCloneImplementation(),
                data: hex"01",
                initDataPerNetwork: false,
                initData: LibRainDeployClone.noInitDataPerNetwork,
                salt: bytes32(uint256(1)),
                dependencies: dependencies
            }),
            new uint256[](0)
        );
        suite.networks = networks;
        return suite;
    }

    function arbitrumOnly() internal pure returns (string[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return networks;
    }

    /// The per-network clone recording `chainIds`, declared on Arbitrum One and Polygon.
    function perNetwork(NetworkDependency[] memory dependencies, uint256[] memory chainIds)
        internal
        view
        returns (DeploySuite memory)
    {
        CloneDeploy memory clone = perNetworkClone("per-network", bytes32(uint256(2)));
        clone.dependencies = dependencies;
        DeploySuite memory suite = LibRainDeployCloneMechanism.cloneSuite(clone, chainIds);
        suite.networks = perNetworkCloneNetworks();
        return suite;
    }

    function arbitrumChainId() internal pure returns (uint256[] memory) {
        uint256[] memory chainIds = new uint256[](1);
        chainIds[0] = PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID;
        return chainIds;
    }

    /// `suite` under `tag` with its payload unchanged.
    function retagged(DeploySuite memory suite, bytes32 tag) internal view returns (DeploySuite memory) {
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(tag, LibRainDeployCloneMechanism.payload(suite)));
        return suite;
    }

    /// The registry beacon proxy's factory, registry and implementation.
    function registryDependencies() internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](3);
        dependencies[0] = exampleCloneDependencies()[0];
        dependencies[1] = DeployDependency({deployedAddress: REGISTRY, codeHash: keccak256(hex"00")});
        dependencies[2] = exampleCloneDependencies()[1];
        return dependencies;
    }

    /// A registry beacon proxy with a beacon on Arbitrum One alone, declared on Arbitrum One and Polygon.
    function registryBeaconProxyOnArbitrum(NetworkDependency[] memory dependencies)
        internal
        pure
        returns (DeploySuite memory)
    {
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = new RegistryBeaconOnNetwork[](1);
        beaconPerNetwork[0] = RegistryBeaconOnNetwork({
            chainId: PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
            beacon: BEACON,
            codeHash: bytes32(uint256(1)),
            proxyCodeHash: keccak256(PROXY_RUNTIME_CODE),
            proxyRuntimeCode: PROXY_RUNTIME_CODE,
            implementation: exampleCloneImplementation()
        });
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            RegistryBeaconProxyDeploy({
                suite: "registry-beacon-proxy",
                factory: exampleCloneFactory(),
                registry: REGISTRY,
                authority: AUTHORITY,
                beaconName: LibRegistryBeaconProxyTest.BEACON_NAME,
                beaconPerNetwork: beaconPerNetwork,
                data: hex"",
                salt: bytes32(uint256(3)),
                dependencies: dependencies,
                runtimeCode: PROXY_RUNTIME_CODE
            })
        );
        suite.networks = perNetworkCloneNetworks();
        return suite;
    }

    function testOneDataCloneRefusesAnImplementationMissingOnACoveredNetwork() external {
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(oneDataClone(implementationOnArbitrumOnly(), perNetworkCloneNetworks()))
        );
    }

    function testOneDataCloneRefusesAFactoryMissingOnACoveredNetwork() external {
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneFactory())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(oneDataClone(factoryOnNeither(), perNetworkCloneNetworks()))
        );
    }

    function testOneDataClonePassesMissingOnlyOnAnUndeclaredNetwork() external view {
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(oneDataClone(implementationOnArbitrumOnly(), arbitrumOnly()))
        );
    }

    function testPerNetworkCloneRefusesAnImplementationMissingOnARecordedNetwork() external {
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(perNetwork(implementationOnArbitrumOnly(), perNetworkCloneChainIds()))
        );
    }

    function testPerNetworkCloneRefusesAFactoryMissingOnARecordedNetwork() external {
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneFactory())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(perNetwork(factoryOnNeither(), perNetworkCloneChainIds()))
        );
    }

    function testPerNetworkClonePassesMissingOnlyOnAnUnrecordedNetwork() external view {
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(perNetwork(implementationOnArbitrumOnly(), arbitrumChainId()))
        );
    }

    function testBeaconProxyRefusesABeaconMissingOnACoveredNetwork() external {
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(
                retagged(
                    oneDataClone(implementationOnArbitrumOnly(), perNetworkCloneNetworks()), BEACON_PROXY_MECHANISM
                )
            )
        );
    }

    function testPerNetworkBeaconProxyRefusesABeaconMissingOnARecordedNetwork() external {
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(
                retagged(
                    perNetwork(implementationOnArbitrumOnly(), perNetworkCloneChainIds()),
                    BEACON_PROXY_PER_NETWORK_MECHANISM
                )
            )
        );
    }

    function testRegistryBeaconProxyPassesMissingOnlyOnANetworkWithoutItsBeacon() external view {
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(
                registryBeaconProxyOnArbitrum(on(LibRainDeploy.ARBITRUM_ONE, registryDependencies()))
            )
        );
    }

    function testRegistryBeaconProxyRefusesAFactoryMissingOnItsBeaconsNetwork() external {
        DeployDependency[] memory dependencies = registryDependencies();
        dependencies[0] = DeployDependency({deployedAddress: address(0xFAC7), codeHash: keccak256(hex"00")});
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneFactory())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(
                registryBeaconProxyOnArbitrum(on(LibRainDeploy.ARBITRUM_ONE, dependencies))
            )
        );
    }

    function testRegistryBeaconProxyRefusesDependenciesOnlyOnANetworkWithoutItsBeacon() external {
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneFactory())
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(
                registryBeaconProxyOnArbitrum(on(LibRainDeploy.POLYGON, registryDependencies()))
            )
        );
    }

    function testRegistryBeaconProxyRefusesAnImplementationMissingOnItsBeaconsNetwork() external {
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = registryDependencies()[0];
        dependencies[1] = registryDependencies()[1];
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyImplementationUndeclared.selector,
                exampleCloneImplementation()
            )
        );
        this.externalCheckDeclarationDependencies(
            LibEncodableDeploySuite.encodable(
                registryBeaconProxyOnArbitrum(on(LibRainDeploy.ARBITRUM_ONE, dependencies))
            )
        );
    }

    /// A suite outside the clone layer is not read as a clone, whatever its dependencies.
    function testNonCloneLayerSuitesAreSkipped() external view {
        DeploySuite memory suite = oneDataClone(new NetworkDependency[](0), perNetworkCloneNetworks());
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(keccak256("some.other.mechanism"), hex"ff"));
        this.externalCheckDeclarationDependencies(LibEncodableDeploySuite.encodable(suite));
        suite.mechanismData = LibLazyBytes.inlined(hex"");
        this.externalCheckDeclarationDependencies(LibEncodableDeploySuite.encodable(suite));
    }

    function testNoReleasedSuitesPasses() external view {
        DeployDeclaration memory d;
        LibRainDeployCloneOnChainChecks.checkDeclarationDependencies(d);
    }

    function testOneDataCloneCoversEveryChain(uint256 chainId) external view {
        assertTrue(
            this.externalCoversChain(
                LibEncodableDeploySuite.encodable(oneDataClone(implementationOnArbitrumOnly(), arbitrumOnly())), chainId
            )
        );
    }

    function testPerNetworkCloneCoversOnlyItsRecordedChains() external view {
        DeploySuite memory suite = perNetwork(implementationOnArbitrumOnly(), arbitrumChainId());
        assertTrue(
            this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID)
        );
        assertFalse(
            this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), PER_NETWORK_CLONE_POLYGON_CHAIN_ID)
        );
        assertFalse(this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), 0));

        suite = perNetwork(implementationOnArbitrumOnly(), perNetworkCloneChainIds());
        assertTrue(
            this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID)
        );
        assertTrue(
            this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), PER_NETWORK_CLONE_POLYGON_CHAIN_ID)
        );
        assertFalse(this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), 8453));
    }

    function testRegistryBeaconProxyCoversOnlyItsBeaconsChains() external view {
        DeploySuite memory suite = registryBeaconProxyOnArbitrum(new NetworkDependency[](0));
        assertTrue(
            this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID)
        );
        assertFalse(
            this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), PER_NETWORK_CLONE_POLYGON_CHAIN_ID)
        );
        assertFalse(this.externalCoversChain(LibEncodableDeploySuite.encodable(suite), 0));
    }
}
