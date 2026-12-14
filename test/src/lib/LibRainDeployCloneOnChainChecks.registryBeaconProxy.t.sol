// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRainDeployBeaconResolution} from "../../../src/lib/LibRainDeployBeaconResolution.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployCloneOnChainChecks,
    RegistryBeaconOwnedByDeployKey
} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";

/// @title LibRainDeployCloneOnChainChecksRegistryBeaconProxyTest
/// @notice `checkOnChain` passes a registry beacon proxy suite whose binding on the network resolves to its declared
/// beacon, with no beacon in the layer config, and refuses `RegistryBeaconProxyBeaconMismatch` when the binding
/// resolves to another. It refuses `RegistryBeaconOwnedByDeployKey` when any remembered wallet owns the beacon on the
/// chain checked, and passes when none does.
contract LibRainDeployCloneOnChainChecksRegistryBeaconProxyTest is Test {
    uint256 constant ARBITRUM_ONE_CHAIN_ID = 42161;

    function checkOnChain(EncodableDeploySuite memory suiteEncoded) external view {
        DeploySuite memory suite = suiteEncoded.lazy();
        DeployDeclaration memory d;
        LibRainDeployCloneMechanism.extend(d);
        LibRainDeployCloneOnChainChecks.checkOnChain(
            d, suite, LibRainDeploy.ARBITRUM_ONE, ARBITRUM_ONE_CHAIN_ID, suite.storedDeployedAddress
        );
    }

    function liveSuite() internal returns (RegistryBeaconProxyParams memory, DeploySuite memory) {
        return liveSuiteOwnedBy(address(this));
    }

    function testCheckOnChainPassesARegistryBeaconProxyWhoseBindingResolvesToItsDeclaredBeacon() external {
        (, DeploySuite memory suite) = liveSuite();
        this.checkOnChain(LibEncodableDeploySuite.encodable(suite));
    }

    function testCheckOnChainRefusesARegistryBeaconProxyWhoseBindingResolvesToAnotherBeacon() external {
        (RegistryBeaconProxyParams memory params, DeploySuite memory suite) = liveSuite();
        address bound = address(new UpgradeableBeacon(address(new MockCloneableV2()), address(this)));
        vm.warp(block.timestamp + 1);
        LibRegistryBeaconProxyTest.bind(vm, params.registry, bound);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                params.beaconPerNetwork[0].beacon,
                bound
            )
        );
        this.checkOnChain(LibEncodableDeploySuite.encodable(suite));
    }

    function checkOnChainOn(EncodableDeploySuite memory suiteEncoded, uint256 chainId) external view {
        DeploySuite memory suite = suiteEncoded.lazy();
        DeployDeclaration memory d;
        LibRainDeployCloneMechanism.extend(d);
        LibRainDeployCloneOnChainChecks.checkOnChain(
            d,
            suite,
            LibRainDeployBeaconResolution.networkName(LibRainDeploy.supportedNetworkConfigs(), chainId),
            chainId,
            address(0)
        );
    }

    /// Three remembered keys' wallets.
    function rememberThree(uint256 seed) internal returns (address[] memory) {
        address[] memory wallets = new address[](3);
        for (uint256 i = 0; i < wallets.length; i++) {
            wallets[i] = vm.rememberKey(uint256(keccak256(abi.encode(seed, i))));
        }
        return wallets;
    }

    function liveSuiteOwnedBy(address beaconOwner)
        internal
        returns (RegistryBeaconProxyParams memory, DeploySuite memory)
    {
        vm.chainId(ARBITRUM_ONE_CHAIN_ID);
        RegistryBeaconProxyParams memory params = LibRegistryBeaconProxyTest.live(
            vm, address(new MockCloneableV2()), beaconOwner, hex"deadbeef", bytes32(uint256(5))
        );
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(
                "registry-beacon-proxy@0_0_1", params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
            )
        );
        return (params, suite);
    }

    /// Whichever of three remembered wallets owns the beacon, the suite is refused naming the beacon.
    function testCheckOnChainRefusesARegistryBeaconProxyWhoseBeaconARememberedWalletOwns(uint8 which) external {
        address[] memory wallets = rememberThree(1);
        (RegistryBeaconProxyParams memory params, DeploySuite memory suite) =
            liveSuiteOwnedBy(wallets[bound(which, 0, wallets.length - 1)]);
        vm.expectRevert(
            abi.encodeWithSelector(
                RegistryBeaconOwnedByDeployKey.selector, ARBITRUM_ONE_CHAIN_ID, params.beaconPerNetwork[0].beacon
            )
        );
        this.checkOnChain(LibEncodableDeploySuite.encodable(suite));
    }

    /// Remembered wallets that do not own the beacon do not refuse it.
    function testCheckOnChainPassesARegistryBeaconProxyWhoseBeaconNoRememberedWalletOwns(address owner) external {
        vm.assume(owner != address(0));
        address[] memory wallets = rememberThree(2);
        for (uint256 i = 0; i < wallets.length; i++) {
            vm.assume(owner != wallets[i]);
        }
        (, DeploySuite memory suite) = liveSuiteOwnedBy(owner);
        this.checkOnChain(LibEncodableDeploySuite.encodable(suite));
    }

    /// Three chains, each on its own beacon bound in turn, a remembered wallet owning only Base's: refused on Base
    /// naming Base's beacon, passed on the others, refused on a chain the suite does not list.
    function testCheckOnChainReadsEachChainsOwnRegistryBeaconOwner() external {
        address deployKey = rememberThree(3)[0];
        uint256[] memory chainIds = new uint256[](3);
        chainIds[0] = 42161;
        chainIds[1] = 8453;
        chainIds[2] = 137;
        address[] memory owners = new address[](3);
        owners[0] = address(0xB0B);
        owners[1] = deployKey;
        owners[2] = address(0xCAFE);
        (RegistryBeaconProxyParams memory params,) = liveSuiteOwnedBy(owners[0]);
        address first = params.beaconPerNetwork[0].beacon;
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            address onChain = i == 0 ? first : address(new UpgradeableBeacon(address(new MockCloneableV2()), owners[i]));
            params.beaconPerNetwork[i] = LibRegistryBeaconProxyTest.onNetwork(vm, params, chainIds[i], onChain);
        }
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(
                "registry-beacon-proxy@0_0_1", params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
            )
        );

        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.warp(block.timestamp + 1);
            LibRegistryBeaconProxyTest.bind(vm, params.registry, params.beaconPerNetwork[i].beacon);
            if (owners[i] == deployKey) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        RegistryBeaconOwnedByDeployKey.selector, chainIds[i], params.beaconPerNetwork[i].beacon
                    )
                );
            }
            this.checkOnChainOn(LibEncodableDeploySuite.encodable(suite), chainIds[i]);
        }
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, 1)
        );
        this.checkOnChainOn(LibEncodableDeploySuite.encodable(suite), 1);
    }

    /// One beacon listed for each of two chains is refused on each while a remembered wallet owns it, and passed on
    /// each once ownership moves to an address no remembered wallet holds.
    function testCheckOnChainReadsOneRegistryBeaconListedPerChain() external {
        address deployKey = rememberThree(4)[2];
        (RegistryBeaconProxyParams memory params,) = liveSuiteOwnedBy(deployKey);
        address shared = params.beaconPerNetwork[0].beacon;
        RegistryBeaconOnNetwork[] memory both = new RegistryBeaconOnNetwork[](2);
        both[0] = LibRegistryBeaconProxyTest.onNetwork(vm, params, 42161, shared);
        both[1] = LibRegistryBeaconProxyTest.onNetwork(vm, params, 8453, shared);
        params.beaconPerNetwork = both;
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(
                "registry-beacon-proxy@0_0_1", params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
            )
        );
        for (uint256 i = 0; i < both.length; i++) {
            vm.expectRevert(abi.encodeWithSelector(RegistryBeaconOwnedByDeployKey.selector, both[i].chainId, shared));
            this.checkOnChainOn(LibEncodableDeploySuite.encodable(suite), both[i].chainId);
        }
        vm.prank(deployKey);
        UpgradeableBeacon(shared).transferOwnership(address(0xB0B));
        for (uint256 i = 0; i < both.length; i++) {
            this.checkOnChainOn(LibEncodableDeploySuite.encodable(suite), both[i].chainId);
        }
    }
}
