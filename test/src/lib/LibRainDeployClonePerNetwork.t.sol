// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.58/src/lib/LibRainDeploy.sol";
import {CloneNetworks, CloneParams, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {
    exampleCloneDependencies,
    exampleCloneFactory,
    exampleCloneImplementation,
    exampleCloneNetworkDependencies
} from "../../abstract/ExampleCloneDeploys.sol";
import {LibNetworkDependencies} from "../../lib/LibNetworkDependencies.sol";

/// @title LibRainDeployClonePerNetworkTest Tests for `LibRainDeployClone`'s per-network checks and
/// entry resolution.
contract LibRainDeployClonePerNetworkTest is Test {
    /// A salt with bytes set across the whole word.
    bytes32 constant TEST_SALT = 0x1122334455667788990011223344556677889900112233445566778899001122;

    /// A per-network clone over the given factory and implementation, with one entry per chain id,
    /// each with its own init data.
    /// @param factory The factory.
    /// @param implementation The implementation.
    /// @param chainIds The chain id of each entry.
    /// @return The per-network clone, each entry's address derived.
    function cloneNetworks(address factory, address implementation, uint256[] memory chainIds)
        internal
        pure
        returns (CloneNetworks memory)
    {
        CloneNetworks memory clones = CloneNetworks({
            factory: factory,
            implementation: implementation,
            salt: TEST_SALT,
            networks: new ChainDeploy[](chainIds.length)
        });
        for (uint256 i = 0; i < chainIds.length; i++) {
            clones.networks[i] =
                ChainDeploy({chainId: chainIds[i], data: abi.encode(chainIds[i]), deployedAddress: address(0)});
            clones.networks[i].deployedAddress =
                LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, i));
        }
        return clones;
    }

    /// Two chain ids, as a list.
    /// @param a The first.
    /// @param b The second.
    /// @return The list.
    function twoChainIds(uint256 a, uint256 b) internal pure returns (uint256[] memory) {
        uint256[] memory chainIds = new uint256[](2);
        chainIds[0] = a;
        chainIds[1] = b;
        return chainIds;
    }

    /// The example clone across Arbitrum One and Polygon.
    /// @return The per-network clone.
    function exampleCloneNetworks() internal pure returns (CloneNetworks memory) {
        return cloneNetworks(exampleCloneFactory(), exampleCloneImplementation(), twoChainIds(42161, 137));
    }

    /// @param clones The per-network clone.
    function externalCheckCloneNetworks(CloneNetworks memory clones) external pure {
        LibRainDeployClone.checkCloneNetworks(clones);
    }

    /// @param network The network checked.
    /// @param chainId Its chain id.
    /// @param clones The per-network clone.
    /// @param dependencies The dependencies declared beside it.
    function externalCheckCloneNetwork(
        string memory network,
        uint256 chainId,
        CloneNetworks memory clones,
        NetworkDependency[] memory dependencies
    ) external pure {
        LibRainDeployClone.checkCloneNetwork(network, chainId, clones, dependencies);
    }

    /// @param clones The per-network clone.
    /// @param chainId The chain id to find.
    /// @return The entry's index.
    function externalCloneNetworkIndex(CloneNetworks memory clones, uint256 chainId) external pure returns (uint256) {
        return LibRainDeployClone.cloneNetworkIndex(clones, chainId);
    }

    /// Whether any fork exists.
    /// @return Whether fork 0 can be selected.
    function anyForkExists() internal returns (bool) {
        (bool forked,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", uint256(0)));
        return forked;
    }

    /// A well-formed per-network clone passes.
    function testCheckCloneNetworksAcceptsDistinctChainIds() external view {
        this.externalCheckCloneNetworks(exampleCloneNetworks());
    }

    /// A per-network clone naming no network is refused.
    function testCheckCloneNetworksRefusesNoNetworks() external {
        CloneNetworks memory clones =
            cloneNetworks(exampleCloneFactory(), exampleCloneImplementation(), new uint256[](0));
        vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.NoCloneNetworks.selector));
        this.externalCheckCloneNetworks(clones);
    }

    /// A chain id named twice is refused, naming it — including when the repeat is not next to the
    /// first, and when it is the LAST entry, so a check that compared only neighbours or stopped
    /// short of the end passes it.
    function testCheckCloneNetworksRefusesADuplicateChainId() external {
        uint256[] memory chainIds = new uint256[](3);
        chainIds[0] = 137;
        chainIds[1] = 42161;
        chainIds[2] = 137;
        CloneNetworks memory clones = cloneNetworks(exampleCloneFactory(), exampleCloneImplementation(), chainIds);
        vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.DuplicateCloneNetwork.selector, 137));
        this.externalCheckCloneNetworks(clones);
    }

    /// The factory and the implementation MUST be declared dependencies on each network, as for a uniform clone.
    function testCheckCloneNetworkRefusesAnUndeclaredDependency() external {
        NetworkDependency[] memory onlyFactory =
            LibNetworkDependencies.without(exampleCloneNetworkDependencies(), exampleCloneImplementation());
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckCloneNetwork(LibRainDeploy.ARBITRUM_ONE, 42161, exampleCloneNetworks(), onlyFactory);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckCloneNetwork(LibRainDeploy.POLYGON, 137, exampleCloneNetworks(), onlyFactory);
    }

    /// Each network's clone is checked against that network's dependencies only: the implementation declared on
    /// Arbitrum One alone passes there and is refused on Polygon.
    function testCheckCloneNetworkRefusesADependencyDeclaredOnlyOnAnotherNetwork() external {
        string[] memory both = new string[](2);
        both[0] = LibRainDeploy.ARBITRUM_ONE;
        both[1] = LibRainDeploy.POLYGON;
        string[] memory arbitrumOne = new string[](1);
        arbitrumOne[0] = LibRainDeploy.ARBITRUM_ONE;
        NetworkDependency[] memory dependencies = new NetworkDependency[](2);
        dependencies[0] = NetworkDependency({networks: both, dependency: exampleCloneDependencies()[0]});
        dependencies[1] = NetworkDependency({networks: arbitrumOne, dependency: exampleCloneDependencies()[1]});
        assertEq(exampleCloneDependencies()[1].deployedAddress, exampleCloneImplementation());

        this.externalCheckCloneNetwork(LibRainDeploy.ARBITRUM_ONE, 42161, exampleCloneNetworks(), dependencies);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, exampleCloneImplementation())
        );
        this.externalCheckCloneNetwork(LibRainDeploy.POLYGON, 137, exampleCloneNetworks(), dependencies);
    }

    /// Every entry is found by its chain id, not only the first, and a chain id with no entry is
    /// refused rather than resolved to some entry.
    function testCloneNetworkIndexFindsEveryEntryAndRefusesAnUndeclaredOne() external {
        CloneNetworks memory clones = exampleCloneNetworks();
        assertEq(this.externalCloneNetworkIndex(clones, 42161), 0);
        assertEq(this.externalCloneNetworkIndex(clones, 137), 1);

        vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.CloneNetworkUndeclared.selector, 8453));
        this.externalCloneNetworkIndex(clones, 8453);
    }

    /// Every entry is found at its own index, the first and the last included.
    function testFindCloneNetworkFindsEveryEntryAtItsIndex() external pure {
        uint256[] memory chainIds = new uint256[](3);
        chainIds[0] = 137;
        chainIds[1] = 42161;
        chainIds[2] = 8453;
        CloneNetworks memory clones = cloneNetworks(exampleCloneFactory(), exampleCloneImplementation(), chainIds);
        for (uint256 i = 0; i < chainIds.length; i++) {
            (bool found, uint256 index) = LibRainDeployClone.findCloneNetwork(clones, chainIds[i]);
            assertTrue(found);
            assertEq(index, i);
        }
    }

    /// A chain id with no entry is not found, at index zero, without reverting.
    function testFindCloneNetworkReportsAChainIdWithNoEntryAsNotFound(uint256 chainId) external pure {
        vm.assume(chainId != 42161 && chainId != 137);
        (bool found, uint256 index) = LibRainDeployClone.findCloneNetwork(exampleCloneNetworks(), chainId);
        assertFalse(found);
        assertEq(index, 0);

        CloneNetworks memory none = cloneNetworks(exampleCloneFactory(), exampleCloneImplementation(), new uint256[](0));
        (found, index) = LibRainDeployClone.findCloneNetwork(none, chainId);
        assertFalse(found);
        assertEq(index, 0);
    }

    /// An entry's params are the shared factory, implementation and salt with THAT entry's data, and
    /// two entries with different data are at different addresses.
    function testCloneNetworkParamsIsTheSharedCloneWithTheEntrysData() external pure {
        CloneNetworks memory clones = exampleCloneNetworks();
        for (uint256 i = 0; i < clones.networks.length; i++) {
            CloneParams memory params = LibRainDeployClone.cloneNetworkParams(clones, i);
            assertEq(params.factory, clones.factory);
            assertEq(params.implementation, clones.implementation);
            assertEq(params.salt, clones.salt);
            assertEq(params.data, clones.networks[i].data);
        }
        assertNotEq(clones.networks[0].deployedAddress, clones.networks[1].deployedAddress);
    }
}
