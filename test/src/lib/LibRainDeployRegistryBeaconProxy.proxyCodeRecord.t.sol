// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {ConfigRegistry} from "rain-deploy-0.1.60/src/concrete/ConfigRegistry.sol";
import {LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRainDeployBeaconResolution} from "../../../src/lib/LibRainDeployBeaconResolution.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibRainDeployCloneOnChainChecks} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyDeploy,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";

/// @title LibRainDeployRegistryBeaconProxyProxyCodeRecordTest
/// @notice One chain's undeclared or incoherent proxy code, or undeclared implementation code, is refused wherever a
/// registry beacon proxy suite is read.
contract LibRainDeployRegistryBeaconProxyProxyCodeRecordTest is Test {
    string constant SUITE = "registry-beacon-proxy";

    address constant BEACON_OWNER = address(0xB0B);

    bytes internal sParamsData;

    /// Arbitrum One, Base and Polygon, each on its own beacon serving its own implementation, with the proxy code that
    /// beacon gives.
    function setUp() external {
        RegistryBeaconProxyParams memory params = RegistryBeaconProxyParams({
            factory: address(0xFAC7),
            registry: address(0x12E6),
            authority: LibRegistryBeaconProxyTest.AUTHORITY,
            beaconName: LibRegistryBeaconProxyTest.BEACON_NAME,
            beaconPerNetwork: new RegistryBeaconOnNetwork[](3),
            data: hex"deadbeef",
            salt: bytes32(uint256(5))
        });
        uint256[3] memory chainIds = [uint256(42161), 8453, 137];
        address[3] memory beacons = [address(0xBEAC1), address(0xBEAC2), address(0xBEAC3)];
        for (uint256 i = 0; i < 3; i++) {
            address implementation = address(new MockCloneableV2());
            params.beaconPerNetwork[i] = LibRegistryBeaconProxyTest.withProxyCode(
                vm,
                params,
                RegistryBeaconOnNetwork({
                    chainId: chainIds[i],
                    beacon: beacons[i],
                    codeHash: keccak256(abi.encode(chainIds[i])),
                    proxyCodeHash: bytes32(0),
                    proxyRuntimeCode: "",
                    implementation: implementation
                })
            );
        }
        sParamsData = abi.encode(params);
    }

    function threeChains() internal view returns (RegistryBeaconProxyParams memory) {
        return abi.decode(sParamsData, (RegistryBeaconProxyParams));
    }

    function goodSuite() internal view returns (DeploySuite memory) {
        RegistryBeaconProxyParams memory params = threeChains();
        return
            externalSuite(
                LibRegistryBeaconProxyTest.declared(SUITE, params, params.beaconPerNetwork[0].proxyRuntimeCode)
            ).lazy();
    }

    function externalBeaconOnNetwork(RegistryBeaconProxyParams memory params, uint256 chainId)
        external
        pure
        returns (RegistryBeaconOnNetwork memory)
    {
        return LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, chainId);
    }

    function externalCheckProxyCode(RegistryBeaconProxyParams memory params, bytes memory runtimeCode) external pure {
        LibRainDeployRegistryBeaconProxy.checkProxyCode(params, runtimeCode);
    }

    function externalSuite(RegistryBeaconProxyDeploy memory proxy) public pure returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(LibRainDeployCloneMechanism.registryBeaconProxySuite(proxy));
    }

    function externalExpectedBytecodeHash(EncodableDeploySuite memory suiteEncoded, uint256 chainId)
        external
        pure
        returns (bytes32)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return LibRainDeployCloneMechanism.expectedBytecodeHash(suite, chainId);
    }

    function externalDeployParams(EncodableDeploySuite memory suiteEncoded, uint256 chainId, address expected)
        external
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        LibRainDeployCloneMechanism.deployParams(vm, suite, chainId, expected);
    }

    function externalDeployStepLocally(bytes memory paramsData) external returns (address) {
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStepLocally(vm, address(this), paramsData);
    }

    /// Entry `k`'s registry and beacon placed as their constructors leave them, as declared dependencies would be.
    function placeDependencies(RegistryBeaconProxyParams memory params, uint256 k) internal {
        vm.etch(params.registry, address(new ConfigRegistry()).code);
        LibRegistryBeaconProxyTest.placeBeacon(
            vm, params.beaconPerNetwork[k].beacon, params.beaconPerNetwork[k].implementation, BEACON_OWNER
        );
    }

    function externalCheckBeacon(string memory network, RegistryBeaconProxyParams memory params) external view {
        LibRainDeployRegistryBeaconProxy.checkBeacon(network, block.chainid, params);
    }

    /// The stored runtime code is another chain's good code, so only entry `k` can be refused.
    function expectRefusedEverywhere(RegistryBeaconProxyParams memory spoiled, uint256 k, bytes memory refusal)
        internal
    {
        uint256 chainId = spoiled.beaconPerNetwork[k].chainId;
        bytes memory otherCode = threeChains().beaconPerNetwork[(k + 1) % 3].proxyRuntimeCode;
        DeploySuite memory suite = LibRainDeployCloneMechanism.withPayload(goodSuite(), abi.encode(spoiled));
        vm.chainId(chainId);

        vm.expectRevert(refusal);
        this.externalBeaconOnNetwork(spoiled, chainId);

        vm.expectRevert(refusal);
        this.externalCheckProxyCode(spoiled, otherCode);

        vm.expectRevert(refusal);
        this.externalSuite(LibRegistryBeaconProxyTest.declared(SUITE, spoiled, otherCode));

        vm.expectRevert(refusal);
        this.externalExpectedBytecodeHash(LibEncodableDeploySuite.encodable(suite), chainId);

        vm.expectRevert(refusal);
        this.externalDeployParams(LibEncodableDeploySuite.encodable(suite), chainId, suite.storedDeployedAddress);

        vm.expectRevert(refusal);
        this.externalDeployStepLocally(abi.encode(spoiled));

        vm.expectRevert(refusal);
        this.externalCheckBeacon("spoiled", spoiled);
    }

    function testAZeroProxyCodeHashOnOneChainIsRefusedEverywhere(uint8 at) external {
        uint256 k = at % 3;
        RegistryBeaconProxyParams memory spoiled = threeChains();
        spoiled.beaconPerNetwork[k].proxyCodeHash = bytes32(0);
        expectRefusedEverywhere(
            spoiled,
            k,
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyCodeNotDeclared.selector,
                spoiled.beaconPerNetwork[k].chainId
            )
        );
    }

    function testEmptyProxyRuntimeCodeOnOneChainIsRefusedEverywhere(uint8 at) external {
        uint256 k = at % 3;
        RegistryBeaconProxyParams memory spoiled = threeChains();
        spoiled.beaconPerNetwork[k].proxyRuntimeCode = "";
        expectRefusedEverywhere(
            spoiled,
            k,
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyCodeNotDeclared.selector,
                spoiled.beaconPerNetwork[k].chainId
            )
        );
    }

    function testProxyRuntimeCodeNotHashingToItsHashOnOneChainIsRefusedEverywhere(
        uint8 at,
        bytes32 declared,
        bytes memory code
    ) external {
        vm.assume(declared != bytes32(0) && code.length > 0 && keccak256(code) != declared);
        uint256 k = at % 3;
        RegistryBeaconProxyParams memory spoiled = threeChains();
        spoiled.beaconPerNetwork[k].proxyCodeHash = declared;
        spoiled.beaconPerNetwork[k].proxyRuntimeCode = code;
        expectRefusedEverywhere(
            spoiled,
            k,
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyCodeHashIncoherent.selector,
                spoiled.beaconPerNetwork[k].chainId,
                declared,
                keccak256(code)
            )
        );
    }

    /// Entry `k`'s implementation dropped from `goodSuite`'s dependencies, or declared with no code hash when `empty`.
    function withoutImplementation(uint256 k, bool empty) internal view returns (DeploySuite memory) {
        DeploySuite memory suite = goodSuite();
        address implementation = threeChains().beaconPerNetwork[k].implementation;
        NetworkDependency[] memory dependencies = suite.dependencies.get();
        for (uint256 i = 0; i < dependencies.length; i++) {
            if (dependencies[i].dependency.deployedAddress == implementation) {
                if (empty) {
                    dependencies[i].dependency.codeHash = bytes32(0);
                } else {
                    dependencies[i].dependency.deployedAddress = address(0xDEAD);
                }
            }
        }
        suite.dependencies = LibLazyBytes.inlined(dependencies);
        return suite;
    }

    function externalCheckDependencies(EncodableDeploySuite memory suiteEncoded, uint256 chainId) external pure {
        DeploySuite memory suite = suiteEncoded.lazy();
        LibRainDeployCloneOnChainChecks.checkDependencies(suite, networkOf(chainId), chainId);
    }

    /// @return The supported network `chainId` is.
    function networkOf(uint256 chainId) internal pure returns (string memory) {
        return LibRainDeployBeaconResolution.networkName(LibRainDeploy.supportedNetworkConfigs(), chainId);
    }

    /// Entry `k`'s chain refuses its implementation missing from the dependencies; another entry's chain checks only
    /// its own implementation, so it passes.
    function testAnImplementationNotAmongTheDependenciesIsRefused(uint8 at, bool empty) external {
        uint256 k = at % 3;
        DeploySuite memory suite = withoutImplementation(k, empty);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyImplementationUndeclared.selector,
                threeChains().beaconPerNetwork[k].implementation
            )
        );
        this.externalCheckDependencies(
            LibEncodableDeploySuite.encodable(suite), threeChains().beaconPerNetwork[k].chainId
        );
        this.externalCheckDependencies(
            LibEncodableDeploySuite.encodable(suite), threeChains().beaconPerNetwork[(k + 1) % 3].chainId
        );
    }

    /// Every supported network declares the factory, the registry and each entry's implementation with its code.
    function testGoodSuiteDeclaresEachImplementationWithItsCode() external view {
        DeploySuite memory suite = goodSuite();
        RegistryBeaconProxyParams memory params = threeChains();
        string[] memory networks = LibRainDeploy.supportedNetworks();
        assertEq(suite.dependencies.get().length, 5, "dependencies");
        for (uint256 i = 0; i < 3; i++) {
            NetworkDependency memory entry = suite.dependencies.get()[2 + i];
            assertEq(entry.networks, networks, "networks");
            assertEq(entry.dependency.deployedAddress, params.beaconPerNetwork[i].implementation, "address");
            assertEq(entry.dependency.codeHash, keccak256(type(MockCloneableV2).runtimeCode), "code hash");
        }
    }

    function testDeployStepLocallyRefusesAnImplementationWithNoCode(uint8 at) external {
        uint256 k = at % 3;
        RegistryBeaconProxyParams memory params = threeChains();
        address implementation = params.beaconPerNetwork[k].implementation;
        vm.chainId(params.beaconPerNetwork[k].chainId);
        placeDependencies(params, k);
        vm.etch(implementation, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyImplementationNotPlaced.selector,
                params.beaconPerNetwork[k].chainId,
                implementation
            )
        );
        this.externalDeployStepLocally(abi.encode(params));
    }

    function testDeployStepLocallyRunsTheImplementationAlreadyPlaced(uint8 at) external {
        uint256 k = at % 3;
        RegistryBeaconProxyParams memory params = threeChains();
        vm.chainId(params.beaconPerNetwork[k].chainId);
        placeDependencies(params, k);
        address proxy = this.externalDeployStepLocally(abi.encode(params));
        assertEq(MockCloneableV2(proxy).sInitData(), params.data, "init data");
        assertEq(params.beaconPerNetwork[k].implementation.code, type(MockCloneableV2).runtimeCode, "implementation");
    }

    function testStoredRuntimeCodeThatIsNoChainsProxyCodeIsRefused(bytes memory runtimeCode) external {
        RegistryBeaconProxyParams memory params = threeChains();
        for (uint256 i = 0; i < 3; i++) {
            vm.assume(keccak256(runtimeCode) != params.beaconPerNetwork[i].proxyCodeHash);
        }
        bytes memory refusal = abi.encodeWithSelector(
            LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyRuntimeCodeOnNoNetwork.selector, keccak256(runtimeCode)
        );
        vm.expectRevert(refusal);
        this.externalCheckProxyCode(params, runtimeCode);
        vm.expectRevert(refusal);
        this.externalSuite(LibRegistryBeaconProxyTest.declared(SUITE, params, runtimeCode));
    }

    function testStoredRuntimeCodeThatIsAnyChainsProxyCodeIsAccepted() external view {
        RegistryBeaconProxyParams memory params = threeChains();
        for (uint256 i = 0; i < 3; i++) {
            bytes memory runtimeCode = params.beaconPerNetwork[i].proxyRuntimeCode;
            this.externalCheckProxyCode(params, runtimeCode);
            DeploySuite memory suite =
                this.externalSuite(LibRegistryBeaconProxyTest.declared(SUITE, params, runtimeCode)).lazy();
            assertEq(suite.storedRuntimeCode.get(), runtimeCode);
        }
    }
}
