// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "rain-deploy-0.1.60/src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.60/src/lib/LibRainDeployDeclaration.sol";
import {ICloneableFactoryV7} from "../../../src/interface/ICloneableFactoryV7.sol";
import {
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LocalForkBroadcast} from "../../abstract/LocalForkBroadcast.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";
import {MockOwnable2StepBeacon} from "../../concrete/MockOwnable2StepBeacon.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title RainDeployVerifyChainRegistryBeaconProxyBeaconPerNetworkTest
/// @notice The chain matrix, on local forks, over one registry beacon proxy suite on Arbitrum One, Base and Polygon,
/// each chain binding the name to its own beacon.
contract RainDeployVerifyChainRegistryBeaconProxyBeaconPerNetworkTest is RainDeployVerifyChain, LocalForkBroadcast {
    string constant PROXY_SUITE = "registry-beacon-proxy@0_0_1";

    bytes internal sParamsData;
    bytes internal sReleasedData;

    function storedParams() internal view returns (RegistryBeaconProxyParams memory) {
        return abi.decode(sParamsData, (RegistryBeaconProxyParams));
    }

    function networks() internal pure returns (string[] memory) {
        string[] memory names = new string[](3);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.BASE;
        names[2] = LibRainDeploy.POLYGON;
        return names;
    }

    function expectedBytecodeHash(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes32)
    {
        return LibRainDeployCloneMechanism.expectedBytecodeHash(suite, chainId);
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        RegistryBeaconProxyParams memory params = storedParams();
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, networks());
        LibRainDeployCloneMechanism.extend(d);
        LibExternalDeployments.add(d, LibRegistryBeaconProxyTest.externalDeploymentsOf(params));
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = abi.decode(sReleasedData, (EncodableDeploySuite)).lazy();
        LibRainDeployDeclaration.addReleased(d, released);
        return d;
    }

    /// A factory and registry, and a beacon per network, each serving its own implementation: an `UpgradeableBeacon`
    /// on Arbitrum One, a `MockOwnable2StepBeacon` on Base and an `UpgradeableBeacon` under another owner on Polygon.
    function setUp() external {
        RegistryBeaconProxyParams memory params = LibRegistryBeaconProxyTest.live(
            vm, address(new MockCloneableV2()), address(this), hex"deadbeef", bytes32(uint256(5))
        );
        address[3] memory beacons = [
            params.beaconPerNetwork[0].beacon,
            address(new MockOwnable2StepBeacon(address(new MockCloneableV2()), address(this))),
            address(new UpgradeableBeacon(address(new MockCloneableV2()), address(0xB0B)))
        ];
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks());
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](3);
        for (uint256 i = 0; i < 3; i++) {
            params.beaconPerNetwork[i] =
                LibRegistryBeaconProxyTest.onNetwork(vm, params, configs[i].chainId, beacons[i]);
        }
        sParamsData = abi.encode(params);
        sReleasedData = abi.encode(
            LibEncodableDeploySuite.encodable(
                LibRainDeployCloneMechanism.registryBeaconProxySuite(
                    LibRegistryBeaconProxyTest.declared(
                        PROXY_SUITE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
                    )
                )
            )
        );
    }

    function proxySuite(RegistryBeaconProxyParams memory params) internal returns (DeploySuite memory) {
        return LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(PROXY_SUITE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params))
        );
    }

    function externalProxySuite(RegistryBeaconProxyParams memory params)
        external
        returns (EncodableDeploySuite memory)
    {
        return LibEncodableDeploySuite.encodable(proxySuite(params));
    }

    /// Selects `network`'s chain id and binds the name to `beacon` there.
    function bindOn(RegistryBeaconProxyParams memory params, SupportedNetwork memory network, address beacon) internal {
        vm.chainId(network.chainId);
        vm.warp(block.timestamp + 1);
        LibRegistryBeaconProxyTest.bind(vm, params.registry, beacon);
    }

    /// Broadcasts `suite` to `network` alone on local forks.
    function externalCheckOnLocalForks(EncodableDeploySuite memory suiteEncoded, string memory network) external {
        DeploySuite memory suite = suiteEncoded.lazy();
        string[] memory target = new string[](1);
        target[0] = network;
        suite.networks = target;
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(suite), target);
    }

    /// On each chain, from the same state: the name bound to that chain's beacon, the proxy simulated locally on that
    /// chain is the one the factory deploys there, at the suite's one address, and the matrix passes the suite there.
    function testOneSuiteOnItsOwnBeaconOnEachOfThreeChainsPassesOnEach() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks());
        uint256 state = vm.snapshotState();
        for (uint256 i = 0; i < configs.length; i++) {
            RegistryBeaconOnNetwork memory onNetwork = params.beaconPerNetwork[i];
            bindOn(params, configs[i], onNetwork.beacon);
            bytes memory simulated = LibRegistryBeaconProxyTest.runtimeOnChain(
                vm, params, LibRegistryBeaconProxyTest.dependenciesOf(params), configs[i].chainId
            );
            address proxy = ICloneableFactoryV7(params.factory)
                .registryBeaconProxy(params.registry, params.authority, params.beaconName, params.data, params.salt);
            assertEq(proxy, suite.storedDeployedAddress, configs[i].name);
            assertEq(proxy.code, simulated, configs[i].name);
            assertEq(MockCloneableV2(proxy).sInitData(), params.data, configs[i].name);
            bytes memory deployed = proxy.code;
            // `LocalForkVm`'s forks are the local EVM the derivation initializes into, so no proxy storage there.
            assertTrue(vm.revertToState(state));
            bindOn(params, configs[i], onNetwork.beacon);
            vm.etch(proxy, deployed);
            this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), configs[i].name);
            assertTrue(vm.revertToState(state));
        }
    }

    /// The suite's one address on every chain, the address a suite listing only one of its beacons has.
    function testOneSuiteOverThreeChainsHasOneAddress() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        RegistryBeaconProxyParams memory one = storedParams();
        one.beaconPerNetwork = LibRegistryBeaconProxyTest.onlyOn(vm, one, 42161, params.beaconPerNetwork[0].beacon);
        address expected = proxySuite(one).storedDeployedAddress;
        assertEq(suite.storedDeployedAddress, expected);
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks());
        DeployDeclaration memory d = declaration();
        for (uint256 i = 0; i < configs.length; i++) {
            assertEq(LibRainDeployCloneMechanism.deployedAddress(d, suite, configs[i].chainId), expected);
        }
    }

    /// Network `i`'s own proxy code etched at the suite's address on its chain, the name bound to `beacon` there.
    function liveOn(RegistryBeaconProxyParams memory params, DeploySuite memory suite, uint256 i, address beacon)
        internal
    {
        bindOn(params, LibRainDeploy.declaredNetworkConfigs(networks())[i], beacon);
        vm.etch(suite.storedDeployedAddress, storedParams().beaconPerNetwork[i].proxyRuntimeCode);
    }

    function testOneSuiteOverThreeChainsPassesOnEachChainHoldingItsOwnProxyCode() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        string[] memory names = networks();
        uint256 state = vm.snapshotState();
        for (uint256 i = 0; i < names.length; i++) {
            liveOn(params, suite, i, params.beaconPerNetwork[i].beacon);
            this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), names[i]);
            assertTrue(vm.revertToState(state));
        }
    }

    function testOneSuiteOverThreeChainsIsRefusedOnEachChainHoldingAnotherChainsProxyCode() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        string[] memory names = networks();
        uint256 state = vm.snapshotState();
        for (uint256 i = 0; i < names.length; i++) {
            for (uint256 j = 0; j < names.length; j++) {
                if (i == j) {
                    continue;
                }
                liveOn(params, suite, i, params.beaconPerNetwork[i].beacon);
                vm.etch(suite.storedDeployedAddress, params.beaconPerNetwork[j].proxyRuntimeCode);
                vm.expectRevert(
                    abi.encodeWithSelector(
                        LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                        names[i],
                        suite.storedDeployedAddress,
                        params.beaconPerNetwork[i].proxyCodeHash,
                        params.beaconPerNetwork[j].proxyCodeHash
                    )
                );
                this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), names[i]);
                assertTrue(vm.revertToState(state));
            }
        }
    }

    function testOneSuiteOverThreeChainsIsRefusedOnAChainBoundToAnotherChainsBeacon() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        liveOn(params, suite, 1, params.beaconPerNetwork[2].beacon);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconMismatch.selector,
                LibRainDeploy.BASE,
                params.beaconPerNetwork[1].beacon,
                params.beaconPerNetwork[2].beacon
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), LibRainDeploy.BASE);
    }

    function testOneSuiteOverThreeChainsIsRefusedOnAChainWhoseBeaconCodeChanged() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        address beacon = params.beaconPerNetwork[1].beacon;
        liveOn(params, suite, 1, beacon);
        vm.etch(beacon, type(UpgradeableBeacon).runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconCodeHashMismatch.selector,
                LibRainDeploy.BASE,
                beacon,
                params.beaconPerNetwork[1].codeHash,
                keccak256(type(UpgradeableBeacon).runtimeCode)
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), LibRainDeploy.BASE);
    }

    function testOneSuiteOverThreeChainsIsRefusedOnAChainWhoseBeaconHasNoCode() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        address beacon = params.beaconPerNetwork[2].beacon;
        liveOn(params, suite, 2, beacon);
        vm.etch(beacon, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconCodeHashMismatch.selector,
                LibRainDeploy.POLYGON,
                beacon,
                params.beaconPerNetwork[2].codeHash,
                beacon.codehash
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), LibRainDeploy.POLYGON);
    }

    function testOneSuiteOverThreeChainsIsRefusedOnAChainItDoesNotList() external {
        RegistryBeaconProxyParams memory params = storedParams();
        RegistryBeaconOnNetwork[] memory two = new RegistryBeaconOnNetwork[](2);
        two[0] = params.beaconPerNetwork[0];
        two[1] = params.beaconPerNetwork[2];
        params.beaconPerNetwork = two;
        DeploySuite memory suite = proxySuite(params);
        liveOn(params, suite, 1, storedParams().beaconPerNetwork[1].beacon);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, uint256(8453)
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), LibRainDeploy.BASE);
    }

    function testOneSuiteOverThreeChainsIsRefusedOnAChainItListsTwice() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        RegistryBeaconOnNetwork[] memory four = new RegistryBeaconOnNetwork[](4);
        for (uint256 i = 0; i < 3; i++) {
            four[i] = params.beaconPerNetwork[i];
        }
        four[3] = params.beaconPerNetwork[1];
        params.beaconPerNetwork = four;
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconListedTwice.selector, uint256(8453)
            )
        );
        this.externalProxySuite(params);
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(REGISTRY_BEACON_PROXY_MECHANISM, abi.encode(params)));
        liveOn(params, suite, 1, four[1].beacon);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconListedTwice.selector, uint256(8453)
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite), LibRainDeploy.BASE);
    }
}
