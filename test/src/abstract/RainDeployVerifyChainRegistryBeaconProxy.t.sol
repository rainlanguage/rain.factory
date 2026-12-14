// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../../lib/LibEncodableDeploySuite.sol";

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {DeploySuite} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    perNetworkCloneReleaseAddress
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {PerNetworkCloneBeaconVerifyChain} from "../../abstract/PerNetworkCloneBeaconVerifyChain.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title RainDeployVerifyChainRegistryBeaconProxyTest
/// @notice The chain matrix, on local forks, over a registry beacon proxy suite whose binding resolves to the beacon
/// declared on Polygon.
contract RainDeployVerifyChainRegistryBeaconProxyTest is PerNetworkCloneBeaconVerifyChain {
    string constant PROXY_SUITE = "registry-beacon-proxy@0_0_1";

    bytes internal sParamsData;

    function storedParams() internal view returns (RegistryBeaconProxyParams memory) {
        return abi.decode(sParamsData, (RegistryBeaconProxyParams));
    }

    /// Puts the per-network clone release and the beacon at its Polygon clone on every fork, as
    /// `RainDeployVerifyChainBeaconProxyTest` does, plus a factory and a registry binding the beacon.
    function setUp() external {
        DeploySuite memory release = released()[0];
        LibExternalDeployments.etch(vm, declaration(), release.dependencies.get());
        address[] memory addresses = new address[](2);
        addresses[0] = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        addresses[1] = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        for (uint256 i = 0; i < addresses.length; i++) {
            vm.etch(addresses[i], release.storedRuntimeCode.get());
            vm.makePersistent(addresses[i]);
        }
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, addresses[1], OWNER, hex"deadbeef", bytes32(uint256(5)));
        sBeacon = params.beaconPerNetwork[0].beacon;
        params.beaconPerNetwork =
            LibRegistryBeaconProxyTest.onlyOn(vm, params, PER_NETWORK_CLONE_POLYGON_CHAIN_ID, sBeacon);
        sParamsData = abi.encode(params);
        vm.makePersistent(params.factory);
        vm.makePersistent(params.registry);
        vm.makePersistent(sBeacon);
        EncodableExternalDeployment[] memory declared =
            LibEncodableDeploySuite.encodable(LibRegistryBeaconProxyTest.externalDeploymentsOf(params));
        for (uint256 i = 0; i < declared.length; i++) {
            sExternalDeployments.push(declared[i]);
        }
        sExternalDeployments.push(LibExternalDeployments.deployedNow(sBeacon));
    }

    function liveProxySuite() internal returns (DeploySuite memory) {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(PROXY_SUITE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params))
        );
        vm.etch(suite.storedDeployedAddress, suite.storedRuntimeCode.get());
        vm.makePersistent(suite.storedDeployedAddress);
        return suite;
    }

    /// Broadcasts `suite` to Polygon alone on local forks.
    function externalCheckOnLocalForks(EncodableDeploySuite memory suiteEncoded) external {
        DeploySuite memory suite = suiteEncoded.lazy();
        string[] memory polygon = new string[](1);
        polygon[0] = LibRainDeploy.POLYGON;
        suite.networks = polygon;
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(suite), polygon);
    }

    /// Broadcasts `suite` to every declared network on local forks.
    function externalCheckOnEveryLocalFork(EncodableDeploySuite memory suiteEncoded) external {
        DeploySuite memory suite = suiteEncoded.lazy();
        suite.networks = declaration().networks;
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(suite), suite.networks);
    }

    function testRegistryBeaconProxyWhoseBindingResolvesToItsDeclaredBeaconPasses() external {
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(liveProxySuite()));
    }

    function testRegistryBeaconProxyWithOneBeaconListedForEachChainPassesOnEach() external {
        RegistryBeaconProxyParams memory params = storedParams();
        RegistryBeaconOnNetwork[] memory both = new RegistryBeaconOnNetwork[](2);
        both[0] = LibRegistryBeaconProxyTest.onNetwork(vm, params, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID, sBeacon);
        both[1] = LibRegistryBeaconProxyTest.onNetwork(vm, params, PER_NETWORK_CLONE_POLYGON_CHAIN_ID, sBeacon);
        params.beaconPerNetwork = both;
        sParamsData = abi.encode(params);
        this.externalCheckOnEveryLocalFork(LibEncodableDeploySuite.encodable(liveProxySuite()));
    }

    function testRegistryBeaconProxyRequiredOnAChainItDoesNotListIsRefused() external {
        DeploySuite memory suite = liveProxySuite();
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector,
                PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID
            )
        );
        this.externalCheckOnEveryLocalFork(LibEncodableDeploySuite.encodable(suite));
    }

    function testRegistryBeaconProxyWhoseBindingResolvesToAnotherBeaconIsRefused() external {
        DeploySuite memory suite = liveProxySuite();
        address other =
            address(new UpgradeableBeacon(perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID), OWNER));
        vm.makePersistent(other);
        vm.warp(block.timestamp + 1);
        LibRegistryBeaconProxyTest.bind(vm, storedParams().registry, other);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconMismatch.selector,
                LibRainDeploy.POLYGON,
                sBeacon,
                other
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
    }

    function testRegistryBeaconProxyWithAChangedFactoryIsRefusedNamingNetworkAndDependency() external {
        DeploySuite memory suite = liveProxySuite();
        address factory = storedParams().factory;
        bytes32 declared = factory.codehash;
        vm.etch(factory, type(MockCloneFactory).runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.DependencyChanged.selector,
                LibRainDeploy.POLYGON,
                factory,
                declared,
                keccak256(type(MockCloneFactory).runtimeCode)
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
    }
}
