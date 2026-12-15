// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.61/src/lib/LibLazyBytes.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {CloneNetworks, CloneParams, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    BEACON_PROXY_MECHANISM,
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    CLONE_MECHANISM,
    CLONE_PER_NETWORK_MECHANISM,
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";

/// @title LibRainDeployCloneMechanismReferencesTest
/// @notice `references` reports, per network, the factory, the implementation or beacon (a registry beacon proxy's
/// registry, authority, beacon and implementation there) and each word of the init data, the last word's tail
/// zero-padded on the right.
contract LibRainDeployCloneMechanismReferencesTest is Test {
    address constant FACTORY = address(0x1000000000000000000000000000000000000001);
    address constant IMPLEMENTATION = address(0x2000000000000000000000000000000000000002);
    address constant REGISTRY = address(0x3000000000000000000000000000000000000003);
    address constant AUTHORITY = address(0x4000000000000000000000000000000000000004);
    address constant BEACON_A = address(0x5000000000000000000000000000000000000005);
    address constant IMPLEMENTATION_A = address(0x6000000000000000000000000000000000000006);
    address constant BEACON_B = address(0x7000000000000000000000000000000000000007);
    address constant IMPLEMENTATION_B = address(0x8000000000000000000000000000000000000008);

    uint256 constant CHAIN_A = 42161;
    uint256 constant CHAIN_B = 137;

    bytes32 constant SALT = 0x5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a;

    /// 40 bytes: one full word and an 8 byte tail.
    bytes constant DATA_40 = hex"0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728";
    uint256 constant DATA_40_WORD_0 = 0x0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20;
    uint256 constant DATA_40_WORD_1 = 0x2122232425262728000000000000000000000000000000000000000000000000;

    /// 64 bytes: two full words.
    bytes constant DATA_64 =
        hex"a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0";
    uint256 constant DATA_64_WORD_0 = 0xa1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0;
    uint256 constant DATA_64_WORD_1 = 0xc1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0;

    function noDeclaration() internal pure returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        return d;
    }

    function externalReferences(EncodableDeploySuite memory suiteEncoded, uint256 chainId)
        external
        view
        returns (uint256[] memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return LibRainDeployCloneMechanism.referencesOn(noDeclaration(), suite, chainId);
    }

    function oneAddressSuite(bytes32 mechanism, bytes memory data) internal pure returns (DeploySuite memory) {
        EncodableDeploySuite memory blank;
        DeploySuite memory suite = blank.lazy();
        suite.mechanismData = LibLazyBytes.inlined(
            abi.encode(
                mechanism,
                abi.encode(CloneParams({factory: FACTORY, implementation: IMPLEMENTATION, data: data, salt: SALT}))
            )
        );
        return suite;
    }

    /// Chain A carries `DATA_40`, chain B `DATA_64`.
    function perNetworkSuite(bytes32 mechanism) internal pure returns (DeploySuite memory) {
        ChainDeploy[] memory networks = new ChainDeploy[](2);
        networks[0] = ChainDeploy({chainId: CHAIN_A, data: DATA_40, deployedAddress: address(0xA)});
        networks[1] = ChainDeploy({chainId: CHAIN_B, data: DATA_64, deployedAddress: address(0xB)});
        EncodableDeploySuite memory blank;
        DeploySuite memory suite = blank.lazy();
        suite.mechanismData = LibLazyBytes.inlined(
            abi.encode(
                mechanism,
                abi.encode(
                    CloneNetworks({factory: FACTORY, implementation: IMPLEMENTATION, salt: SALT, networks: networks})
                )
            )
        );
        return suite;
    }

    function registrySuite() internal pure returns (DeploySuite memory) {
        RegistryBeaconOnNetwork[] memory beacons = new RegistryBeaconOnNetwork[](2);
        beacons[0] = RegistryBeaconOnNetwork({
            chainId: CHAIN_A,
            beacon: BEACON_A,
            codeHash: bytes32(uint256(0xc0de0a)),
            proxyCodeHash: bytes32(uint256(0xb0de0a)),
            proxyRuntimeCode: hex"aa",
            implementation: IMPLEMENTATION_A
        });
        beacons[1] = RegistryBeaconOnNetwork({
            chainId: CHAIN_B,
            beacon: BEACON_B,
            codeHash: bytes32(uint256(0xc0de0b)),
            proxyCodeHash: bytes32(uint256(0xb0de0b)),
            proxyRuntimeCode: hex"bb",
            implementation: IMPLEMENTATION_B
        });
        EncodableDeploySuite memory blank;
        DeploySuite memory suite = blank.lazy();
        suite.mechanismData = LibLazyBytes.inlined(
            abi.encode(
                REGISTRY_BEACON_PROXY_MECHANISM,
                abi.encode(
                    RegistryBeaconProxyParams({
                        factory: FACTORY,
                        registry: REGISTRY,
                        authority: AUTHORITY,
                        beaconName: keccak256("beacon"),
                        beaconPerNetwork: beacons,
                        data: DATA_40,
                        salt: SALT
                    })
                )
            )
        );
        return suite;
    }

    function assertValues(uint256[] memory actual, uint256[] memory expected) internal pure {
        assertEq(actual.length, expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(actual[i], expected[i]);
        }
    }

    function factoryImplementationThen(uint256 word0, uint256 word1) internal pure returns (uint256[] memory) {
        uint256[] memory expected = new uint256[](4);
        expected[0] = uint256(uint160(FACTORY));
        expected[1] = uint256(uint160(IMPLEMENTATION));
        expected[2] = word0;
        expected[3] = word1;
        return expected;
    }

    /// A clone and a beacon proxy report their factory, implementation or beacon, and each data word, on any chain.
    function testOneAddressSuiteReferencesFactoryImplementationAndDataWords(uint256 chainId) external view {
        bytes32[2] memory mechanisms = [CLONE_MECHANISM, BEACON_PROXY_MECHANISM];
        for (uint256 i = 0; i < mechanisms.length; i++) {
            assertValues(
                LibRainDeployCloneMechanism.referencesOn(
                    noDeclaration(), oneAddressSuite(mechanisms[i], DATA_40), chainId
                ),
                factoryImplementationThen(DATA_40_WORD_0, DATA_40_WORD_1)
            );
            assertValues(
                LibRainDeployCloneMechanism.referencesOn(
                    noDeclaration(), oneAddressSuite(mechanisms[i], DATA_64), chainId
                ),
                factoryImplementationThen(DATA_64_WORD_0, DATA_64_WORD_1)
            );
        }
    }

    /// Empty init data contributes no words.
    function testOneAddressSuiteWithEmptyDataReferencesFactoryAndImplementationOnly(uint256 chainId) external view {
        bytes32[2] memory mechanisms = [CLONE_MECHANISM, BEACON_PROXY_MECHANISM];
        for (uint256 i = 0; i < mechanisms.length; i++) {
            uint256[] memory expected = new uint256[](2);
            expected[0] = uint256(uint160(FACTORY));
            expected[1] = uint256(uint160(IMPLEMENTATION));
            assertValues(
                LibRainDeployCloneMechanism.referencesOn(noDeclaration(), oneAddressSuite(mechanisms[i], ""), chainId),
                expected
            );
        }
    }

    /// Each network of a per-network clone or beacon proxy reports its own data words.
    function testPerNetworkSuiteReferencesEachNetworksOwnData() external view {
        bytes32[2] memory mechanisms = [CLONE_PER_NETWORK_MECHANISM, BEACON_PROXY_PER_NETWORK_MECHANISM];
        for (uint256 i = 0; i < mechanisms.length; i++) {
            DeploySuite memory suite = perNetworkSuite(mechanisms[i]);
            assertValues(
                LibRainDeployCloneMechanism.referencesOn(noDeclaration(), suite, CHAIN_A),
                factoryImplementationThen(DATA_40_WORD_0, DATA_40_WORD_1)
            );
            assertValues(
                LibRainDeployCloneMechanism.referencesOn(noDeclaration(), suite, CHAIN_B),
                factoryImplementationThen(DATA_64_WORD_0, DATA_64_WORD_1)
            );
        }
    }

    function testPerNetworkSuiteRevertsOnAChainWithNoEntry(uint256 chainId) external {
        vm.assume(chainId != CHAIN_A && chainId != CHAIN_B);
        bytes32[2] memory mechanisms = [CLONE_PER_NETWORK_MECHANISM, BEACON_PROXY_PER_NETWORK_MECHANISM];
        for (uint256 i = 0; i < mechanisms.length; i++) {
            DeploySuite memory suite = perNetworkSuite(mechanisms[i]);
            vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.CloneNetworkUndeclared.selector, chainId));
            this.externalReferences(LibEncodableDeploySuite.encodable(suite), chainId);
        }
    }

    function testRegistryBeaconProxyReferencesThatChainsBeaconAndImplementation() external view {
        DeploySuite memory suite = registrySuite();

        uint256[] memory onA = new uint256[](7);
        onA[0] = uint256(uint160(FACTORY));
        onA[1] = uint256(uint160(REGISTRY));
        onA[2] = uint256(uint160(AUTHORITY));
        onA[3] = uint256(uint160(BEACON_A));
        onA[4] = uint256(uint160(IMPLEMENTATION_A));
        onA[5] = DATA_40_WORD_0;
        onA[6] = DATA_40_WORD_1;
        assertValues(LibRainDeployCloneMechanism.referencesOn(noDeclaration(), suite, CHAIN_A), onA);

        uint256[] memory onB = new uint256[](7);
        onB[0] = uint256(uint160(FACTORY));
        onB[1] = uint256(uint160(REGISTRY));
        onB[2] = uint256(uint160(AUTHORITY));
        onB[3] = uint256(uint160(BEACON_B));
        onB[4] = uint256(uint160(IMPLEMENTATION_B));
        onB[5] = DATA_40_WORD_0;
        onB[6] = DATA_40_WORD_1;
        assertValues(LibRainDeployCloneMechanism.referencesOn(noDeclaration(), suite, CHAIN_B), onB);
    }

    function testRegistryBeaconProxyRevertsOnAnUnlistedChain(uint256 chainId) external {
        vm.assume(chainId != CHAIN_A && chainId != CHAIN_B);
        DeploySuite memory suite = registrySuite();
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalReferences(LibEncodableDeploySuite.encodable(suite), chainId);
    }

    /// `references` reports `referencesOn` for each chain id in the order given, repeats included.
    function testReferencesIsReferencesOnEachChainInOrder(bool[8] memory pickA, uint8 length) external view {
        uint256[] memory chainIds = new uint256[](length % 9);
        for (uint256 i = 0; i < chainIds.length; i++) {
            chainIds[i] = pickA[i] ? CHAIN_A : CHAIN_B;
        }
        DeploySuite[3] memory suites = [
            perNetworkSuite(CLONE_PER_NETWORK_MECHANISM),
            perNetworkSuite(BEACON_PROXY_PER_NETWORK_MECHANISM),
            registrySuite()
        ];
        for (uint256 s = 0; s < suites.length; s++) {
            uint256[][] memory batched = LibRainDeployCloneMechanism.references(noDeclaration(), suites[s], chainIds);
            assertEq(batched.length, chainIds.length, "length");
            for (uint256 i = 0; i < chainIds.length; i++) {
                assertValues(
                    batched[i], LibRainDeployCloneMechanism.referencesOn(noDeclaration(), suites[s], chainIds[i])
                );
            }
        }
    }
}
