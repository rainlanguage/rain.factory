// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.44/src/abstract/RainDeploySuitesBase.sol";
import {Prerequisite} from "rain-deploy-0.1.44/src/interface/IMigrationRegistryV5.sol";
import {BeaconState, BeaconTransition, ChainBeacon, DeployBeacon} from "../../../src/lib/LibRainDeployBeacon.sol";
import {
    BEACON_PROXY_MECHANISM,
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    CLONE_MECHANISM,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    BeaconOwnedByDeployKey,
    LibRainDeployCloneOnChainChecks,
    RegistryBeaconOwnedByDeployKey
} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";

/// @title LibRainDeployCloneOnChainChecksBroadcastSeatTest
/// @notice `checkBroadcastSeat` refuses a beacon proxy suite when the deploy key owns any state of a declared beacon,
/// naming the first such state, refuses a registry beacon proxy suite when the deploy key owns its declared beacon,
/// whatever the declared beacons' owners, and does not limit a clone suite.
contract LibRainDeployCloneOnChainChecksBroadcastSeatTest is Test {
    address constant OWNER = address(0xB0B);
    address constant NEW_OWNER = address(0xCAFE);
    address constant DEPLOYER = address(0xD1);

    function beacon(address initialOwner, address[] memory transitionOwners)
        internal
        pure
        returns (DeployBeacon memory)
    {
        BeaconTransition[] memory transitions = new BeaconTransition[](transitionOwners.length);
        for (uint256 i = 0; i < transitionOwners.length; i++) {
            transitions[i] = BeaconTransition({
                migration: Prerequisite({
                    writer: address(0x5AFE), namespace: keccak256("beacons"), migration: bytes32(i + 1)
                }),
                state: BeaconState({implementation: "impl", owner: transitionOwners[i]})
            });
        }
        return DeployBeacon({
            beaconSuite: "",
            beacon: address(0xBEAC),
            beaconCodeHash: bytes32(0),
            initial: BeaconState({implementation: "impl", owner: initialOwner}),
            transitions: transitions
        });
    }

    /// Beacon 0 on 42161: `initial0`, then `NEW_OWNER`. Beacon 1 on 8453: `OWNER`, then `NEW_OWNER`, then `last1`.
    function declaration(address initial0, address last1) internal view returns (DeployDeclaration memory) {
        address[] memory owners0 = new address[](1);
        owners0[0] = NEW_OWNER;
        address[] memory owners1 = new address[](2);
        owners1[0] = NEW_OWNER;
        owners1[1] = last1;
        ChainBeacon[] memory beacons = new ChainBeacon[](2);
        beacons[0] = ChainBeacon({chainId: 42161, beacon: beacon(initial0, owners0)});
        beacons[1] = ChainBeacon({chainId: 8453, beacon: beacon(OWNER, owners1)});
        DeployDeclaration memory d;
        LibRainDeployCloneMechanism.extend(d);
        LibRainDeployCloneMechanism.setBeacons(d, beacons);
        return d;
    }

    function checkBroadcastSeat(bytes32 mechanismId, address initial0, address last1) external view {
        DeploySuite memory suite;
        suite.suite = "suite";
        suite.mechanismData = abi.encode(mechanismId, "");
        LibRainDeployCloneOnChainChecks.checkBroadcastSeat(declaration(initial0, last1), suite, 1, DEPLOYER);
    }

    function checkRegistryBroadcastSeat(DeploySuite memory suite, address declaredOwner) external view {
        LibRainDeployCloneOnChainChecks.checkBroadcastSeat(
            declaration(declaredOwner, declaredOwner), suite, 42161, DEPLOYER
        );
    }

    function registrySuite(address beaconOwner)
        internal
        returns (RegistryBeaconProxyParams memory, DeploySuite memory)
    {
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(
                vm, address(new MockCloneableV2()), beaconOwner, hex"deadbeef", bytes32(uint256(5))
            );
        params.beaconPerNetwork[0].chainId = 42161;
        DeploySuite memory suite =
        LibRainDeployCloneMechanism.registryBeaconProxyCandidate(
            LibRegistryBeaconProxyTest.declared(
                "registry-beacon-proxy@0_0_1", params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
            )
        )
        .snapshot;
        return (params, suite);
    }

    function testBroadcastSeatRefusesTheDeployKeyOwningTheLastStateOfTheLastBeacon() external {
        vm.expectRevert(abi.encodeWithSelector(BeaconOwnedByDeployKey.selector, 8453, 1, 2));
        this.checkBroadcastSeat(BEACON_PROXY_MECHANISM, OWNER, DEPLOYER);
    }

    function testBroadcastSeatRefusesTheDeployKeyOwningTheFirstBeaconsInitialState() external {
        vm.expectRevert(abi.encodeWithSelector(BeaconOwnedByDeployKey.selector, 42161, 0, 0));
        this.checkBroadcastSeat(BEACON_PROXY_PER_NETWORK_MECHANISM, DEPLOYER, OWNER);
    }

    function testBroadcastSeatPassesABeaconProxySuiteNoBeaconStateOfWhichTheDeployKeyOwns() external view {
        this.checkBroadcastSeat(BEACON_PROXY_MECHANISM, OWNER, OWNER);
    }

    function testBroadcastSeatPassesACloneSuiteWhoseDeployKeyOwnsABeacon() external view {
        this.checkBroadcastSeat(CLONE_MECHANISM, DEPLOYER, DEPLOYER);
    }

    function testBroadcastSeatRefusesARegistryBeaconProxyWhoseDeclaredBeaconTheDeployKeyOwns() external {
        (RegistryBeaconProxyParams memory params, DeploySuite memory suite) = registrySuite(DEPLOYER);
        vm.expectRevert(
            abi.encodeWithSelector(RegistryBeaconOwnedByDeployKey.selector, 42161, params.beaconPerNetwork[0].beacon)
        );
        this.checkRegistryBroadcastSeat(suite, OWNER);
    }

    function testBroadcastSeatPassesARegistryBeaconProxyWhoseDeclaredBeaconTheDeployKeyDoesNotOwn() external {
        (, DeploySuite memory suite) = registrySuite(OWNER);
        this.checkRegistryBroadcastSeat(suite, DEPLOYER);
    }

    function checkRegistryBroadcastSeatOn(DeploySuite memory suite, uint256 chainId) external view {
        LibRainDeployCloneOnChainChecks.checkBroadcastSeat(declaration(OWNER, OWNER), suite, chainId, DEPLOYER);
    }

    /// `owners[i]` owns the beacon on `chainIds[i]`, each its own beacon.
    function registrySuiteOver(uint256[] memory chainIds, address[] memory owners)
        internal
        returns (RegistryBeaconProxyParams memory, DeploySuite memory)
    {
        RegistryBeaconProxyParams memory params = LibRegistryBeaconProxyTest.live(
            vm, address(new MockCloneableV2()), owners[0], hex"deadbeef", bytes32(uint256(5))
        );
        address first = params.beaconPerNetwork[0].beacon;
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            address onChain =
                i == 0 ? first : address(new UpgradeableBeacon(address(new MockCloneableV2()), owners[i]));
            params.beaconPerNetwork[i] = LibRegistryBeaconProxyTest.onNetwork(vm, params, chainIds[i], onChain);
        }
        DeploySuite memory suite =
        LibRainDeployCloneMechanism.registryBeaconProxyCandidate(
            LibRegistryBeaconProxyTest.declared(
                "registry-beacon-proxy@0_0_1", params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
            )
        )
        .snapshot;
        return (params, suite);
    }

    /// Three chains, each on its own beacon, the deploy key owning only Base's: refused on Base naming Base's beacon,
    /// passed on the others, refused on a chain the suite does not list.
    function testBroadcastSeatReadsEachChainsOwnRegistryBeacon() external {
        uint256[] memory chainIds = new uint256[](3);
        chainIds[0] = 42161;
        chainIds[1] = 8453;
        chainIds[2] = 137;
        address[] memory owners = new address[](3);
        owners[0] = OWNER;
        owners[1] = DEPLOYER;
        owners[2] = NEW_OWNER;
        (RegistryBeaconProxyParams memory params, DeploySuite memory suite) = registrySuiteOver(chainIds, owners);

        this.checkRegistryBroadcastSeatOn(suite, 42161);
        this.checkRegistryBroadcastSeatOn(suite, 137);
        vm.expectRevert(
            abi.encodeWithSelector(RegistryBeaconOwnedByDeployKey.selector, 8453, params.beaconPerNetwork[1].beacon)
        );
        this.checkRegistryBroadcastSeatOn(suite, 8453);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, 1)
        );
        this.checkRegistryBroadcastSeatOn(suite, 1);
    }

    /// One beacon listed for each of two chains is read on each.
    function testBroadcastSeatReadsOneRegistryBeaconListedPerChain() external {
        (RegistryBeaconProxyParams memory params,) = registrySuite(DEPLOYER);
        address shared = params.beaconPerNetwork[0].beacon;
        RegistryBeaconOnNetwork[] memory both = new RegistryBeaconOnNetwork[](2);
        both[0] = LibRegistryBeaconProxyTest.onNetwork(vm, params, 42161, shared);
        both[1] = LibRegistryBeaconProxyTest.onNetwork(vm, params, 8453, shared);
        params.beaconPerNetwork = both;
        DeploySuite memory suite =
        LibRainDeployCloneMechanism.registryBeaconProxyCandidate(
            LibRegistryBeaconProxyTest.declared(
                "registry-beacon-proxy@0_0_1", params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
            )
        )
        .snapshot;
        for (uint256 i = 0; i < both.length; i++) {
            vm.expectRevert(abi.encodeWithSelector(RegistryBeaconOwnedByDeployKey.selector, both[i].chainId, shared));
            this.checkRegistryBroadcastSeatOn(suite, both[i].chainId);
        }
        vm.prank(DEPLOYER);
        UpgradeableBeacon(shared).transferOwnership(OWNER);
        for (uint256 i = 0; i < both.length; i++) {
            this.checkRegistryBroadcastSeatOn(suite, both[i].chainId);
        }
    }
}
