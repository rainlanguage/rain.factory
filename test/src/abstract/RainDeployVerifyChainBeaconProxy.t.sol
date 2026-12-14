// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {DeploySuite} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {BeaconProxyBeaconUndeclared} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {LibRainDeploy} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    perNetworkCloneChainIds,
    perNetworkCloneNetworks,
    perNetworkCloneReleaseAddress
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {PerNetworkCloneBeaconVerifyChain} from "../../abstract/PerNetworkCloneBeaconVerifyChain.sol";
import {MockBeaconProxyFactory} from "../../concrete/MockBeaconProxyFactory.sol";
import {LibBeaconProxyTest} from "../../lib/LibBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title RainDeployVerifyChainBeaconProxyTest
/// @notice The broadcast, on local forks, of a beacon proxy suite whose beacon is the one declared on Polygon.
contract RainDeployVerifyChainBeaconProxyTest is PerNetworkCloneBeaconVerifyChain {
    /// The beacon proxy suite's key.
    string constant PROXY_SUITE = "beacon-proxy@0_0_1";

    /// The factory the proxy is deployed through.
    address internal sFactory;

    /// Whether the proxy is required on every network rather than Polygon alone.
    bool internal sRequiredEverywhere;

    /// Puts the per-network clone release and the beacon at its Polygon clone on every fork, as
    /// `RainDeployVerifyChainBeaconPerNetworkCloneTestBase` does, plus the factory.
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
        sBeacon = address(new UpgradeableBeacon(addresses[1], OWNER));
        vm.makePersistent(sBeacon);
        sExternalDeployments.push(LibExternalDeployments.deployedNow(sBeacon));
        sFactory = address(new MockBeaconProxyFactory());
        vm.makePersistent(sFactory);
        sExternalDeployments.push(LibExternalDeployments.deployedNow(sFactory));
    }

    /// The one-data proxy suite over `beacon`, live at its derived address on every fork.
    /// @param beacon The beacon the proxy reads.
    /// @return The suite.
    function liveProxySuite(address beacon) internal returns (DeploySuite memory) {
        return liveProxySuite(beacon, false);
    }

    /// The proxy suite over `beacon`, live at each of its derived addresses on every fork.
    /// @param beacon The beacon the proxy reads.
    /// @param initDataPerNetwork Whether its init data, and so its address, is per network.
    /// @return The suite.
    function liveProxySuite(address beacon, bool initDataPerNetwork) internal returns (DeploySuite memory) {
        DeploySuite memory suite = LibRainDeployCloneMechanism.beaconProxySuite(
            LibBeaconProxyTest.declared(
                PROXY_SUITE,
                sFactory,
                beacon,
                hex"deadbeef",
                initDataPerNetwork,
                bytes32(uint256(5)),
                LibBeaconProxyTest.runtimeOf(vm, beacon)
            ),
            perNetworkCloneChainIds()
        );
        suite.networks = perNetworkCloneNetworks();
        address[] memory deployed = deployedAddresses(declaration(), suite);
        for (uint256 i = 0; i < deployed.length; i++) {
            vm.etch(deployed[i], suite.storedRuntimeCode.get());
            vm.makePersistent(deployed[i]);
        }
        return suite;
    }

    /// Broadcasts `suite` on local forks to Polygon alone unless `sRequiredEverywhere` is set.
    /// @param suiteEncoded The suite.
    function externalCheckOnLocalForks(EncodableDeploySuite memory suiteEncoded) external {
        DeploySuite memory suite = suiteEncoded.lazy();
        if (sRequiredEverywhere) {
            suite.networks = perNetworkCloneNetworks();
        } else {
            string[] memory polygon = new string[](1);
            polygon[0] = LibRainDeploy.POLYGON;
            suite.networks = polygon;
        }
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(suite), suite.networks);
    }

    /// A proxy over the beacon declared on Polygon passes on Polygon, with the beacon's own checks run on the beacon
    /// as declared.
    function testProxyOverTheDeclaredBeaconPasses() external {
        DeploySuite memory suite = liveProxySuite(sBeacon);
        bytes memory beaconCode = sBeacon.code;
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
        assertEq(sBeacon.code, beaconCode);
        assertEq(UpgradeableBeacon(sBeacon).owner(), OWNER);
    }

    /// Required on Arbitrum One too, where no beacon is declared, the proxy is refused naming Arbitrum One.
    function testProxyRequiredWhereItsBeaconIsUndeclaredIsRefused() external {
        DeploySuite memory suite = liveProxySuite(sBeacon);
        sRequiredEverywhere = true;
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconProxyBeaconUndeclared.selector, PROXY_SUITE, LibRainDeploy.ARBITRUM_ONE, sBeacon
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
    }

    /// A proxy over a beacon `beacons()` does not declare is refused on Polygon.
    function testProxyOverAnUndeclaredBeaconIsRefused() external {
        address other =
            address(new UpgradeableBeacon(perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID), OWNER));
        vm.makePersistent(other);
        sExternalDeployments.push(LibExternalDeployments.deployedNow(other));
        DeploySuite memory suite = liveProxySuite(other);
        vm.expectRevert(
            abi.encodeWithSelector(BeaconProxyBeaconUndeclared.selector, PROXY_SUITE, LibRainDeploy.POLYGON, other)
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
    }

    /// A declared beacon whose owner moved is caught by the beacon's checks.
    function testProxyOverTheDeclaredBeaconWithAnotherOwnerIsRefused() external {
        DeploySuite memory suite = liveProxySuite(sBeacon);
        address moved = address(0xC0FFEE);
        vm.prank(OWNER);
        UpgradeableBeacon(sBeacon).transferOwnership(moved);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.UnexpectedResolvedAddress.selector, LibRainDeploy.POLYGON, sBeacon, 1, OWNER, moved
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
    }

    /// A per-network proxy over the beacon declared on Polygon passes on Polygon, where it is required.
    function testPerNetworkProxyOverTheDeclaredBeaconPasses() external {
        DeploySuite memory suite = liveProxySuite(sBeacon, true);
        assertEq(
            LibRainDeployCloneMechanism.mechanismTag(suite.mechanismData.get()), BEACON_PROXY_PER_NETWORK_MECHANISM
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
        assertEq(UpgradeableBeacon(sBeacon).owner(), OWNER);
    }

    /// Required on Arbitrum One too, where no beacon is declared, the per-network proxy is refused naming Arbitrum
    /// One and its beacon.
    function testPerNetworkProxyRequiredWhereItsBeaconIsUndeclaredIsRefused() external {
        DeploySuite memory suite = liveProxySuite(sBeacon, true);
        sRequiredEverywhere = true;
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconProxyBeaconUndeclared.selector, PROXY_SUITE, LibRainDeploy.ARBITRUM_ONE, sBeacon
            )
        );
        this.externalCheckOnLocalForks(LibEncodableDeploySuite.encodable(suite));
    }
}
