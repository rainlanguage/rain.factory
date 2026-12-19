// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeploySuite} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {
    ExtendedNetworkAddressMismatch,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {CloneDeploy, CloneNetworks, CloneParams, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_ADMIN,
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_ADMIN,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    onlyFirstRecordedNetwork,
    perNetworkCloneRelease,
    perNetworkCloneReleaseAddress
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {ZoltuDeployOrAdopt} from "../../abstract/ZoltuDeployOrAdopt.sol";
import {PerNetworkCloneDeploy} from "../../concrete/PerNetworkCloneDeploy.sol";
import {UpgradedPerNetworkCloneDeploy} from "../../concrete/UpgradedPerNetworkCloneDeploy.sol";
import {WideReleasePerNetworkCloneDeploy} from "../../concrete/WideReleasePerNetworkCloneDeploy.sol";
import {
    upgradedPerNetworkClone,
    upgradedPerNetworkCloneAddress
} from "../../abstract/UpgradedPerNetworkCloneDeploys.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockCloneable} from "../../concrete/MockCloneable.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

/// @title RainDeployBroadcastClonePerNetworkTest
/// @notice The broadcast of a frozen per-network clone release, selected by its key, to Arbitrum
/// One and Polygon.
contract RainDeployBroadcastClonePerNetworkTest is ZoltuDeployOrAdopt {
    /// The release's recorded `CloneNetworks`, its entries asserted to be Arbitrum One's then
    /// Polygon's.
    /// @param release The release suite.
    /// @return The decoded per-network clone.
    function releaseNetworks(DeploySuite memory release) internal view returns (CloneNetworks memory) {
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(release), (CloneNetworks));
        assertEq(clones.networks.length, 2);
        assertEq(clones.networks[0].chainId, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        assertEq(clones.networks[1].chainId, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        return clones;
    }

    /// Arbitrum One then Polygon.
    /// @return The two networks.
    function bothNetworks() internal pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        return networks;
    }

    /// Polygon at its admin's init data and the address the release derives there, as `extendedNetworks` declares
    /// it before it is broadcast.
    /// @return The declaration.
    function declaredPolygon() internal pure returns (ChainDeploy[] memory) {
        ChainDeploy[] memory networks = new ChainDeploy[](1);
        networks[0] = ChainDeploy({
            chainId: PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
            data: abi.encode(PER_NETWORK_CLONE_POLYGON_ADMIN),
            deployedAddress: perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID)
        });
        return networks;
    }

    /// Whether any fork exists.
    /// @return Whether fork 0 can be selected.
    function anyForkExists() internal returns (bool) {
        (bool forked,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", uint256(0)));
        return forked;
    }

    /// A `LocalForkVm` expected never to start a broadcast.
    /// @return It, as a Vm.
    function localForkVmNeverBroadcasting() internal returns (Vm) {
        LocalForkVm forkVm = new LocalForkVm();
        vm.expectCall(address(forkVm), abi.encodeWithSelector(LocalForkVm.startBroadcast.selector), 0);
        return Vm(address(forkVm));
    }

    /// The release lands at its recorded address on each network, a different address on each,
    /// initialized with that network's admin, and the other network's address stays empty on each
    /// fork.
    function testBroadcastsThePerNetworkReleaseToEachNetworkAtItsOwnAddress() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        vm.makePersistent(address(this));
        vm.makePersistent(address(deploy));

        DeploySuite memory release = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();
        CloneNetworks memory clones = releaseNetworks(release);
        address[] memory recorded = new address[](2);
        recorded[0] = clones.networks[0].deployedAddress;
        recorded[1] = clones.networks[1].deployedAddress;
        assertNotEq(recorded[0], recorded[1], "the two networks' clones must derive apart");

        bytes[] memory admins = new bytes[](2);
        admins[0] = abi.encode(PER_NETWORK_CLONE_ARBITRUM_ONE_ADMIN);
        admins[1] = abi.encode(PER_NETWORK_CLONE_POLYGON_ADMIN);
        uint256[] memory chainIds = new uint256[](2);
        chainIds[0] = PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID;
        chainIds[1] = PER_NETWORK_CLONE_POLYGON_CHAIN_ID;

        string[] memory networks = bothNetworks();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.createSelectFork(networks[i]);
            vm.makePersistent(
                zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode)
            );
            vm.makePersistent(zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode));
            assertEq(recorded[0].code.length, 0, networks[i]);
            assertEq(recorded[1].code.length, 0, networks[i]);
        }

        (address[] memory deployed, uint256[] memory forkIds) =
            deploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(release), networks, 1);
        assertEq(deployed.length, 2);
        assertEq(forkIds.length, 2);
        assertEq(deployed[0], recorded[0]);
        assertEq(deployed[1], recorded[1]);

        for (uint256 i = 0; i < forkIds.length; i++) {
            vm.selectFork(forkIds[i]);
            assertEq(block.chainid, chainIds[i], networks[i]);
            assertEq(recorded[i].codehash, release.storedBytecodeHash, networks[i]);
            assertEq(MockCloneable(recorded[i]).sInitData(), admins[i], networks[i]);
            assertEq(recorded[1 - i].code.length, 0, networks[i]);
        }
    }

    /// A network the release has no entry for is refused by its chain id before any network is
    /// broadcast to, though the networks before it have entries.
    function testBroadcastRefusesAnUndeclaredNetworkBeforeAnyBroadcast() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        DeploySuite memory release = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();

        string[] memory networks = new string[](3);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        networks[2] = LibRainDeploy.BASE;

        Vm forkVm = localForkVmNeverBroadcasting();
        vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.CloneNetworkUndeclared.selector, 8453));
        deploy.externalBroadcastSuite(forkVm, LibEncodableDeploySuite.encodable(release), networks, 1);
    }

    /// A release whose recorded address for one network is not the address that network's data
    /// derives is refused before any network is broadcast to, naming that network's recorded and derived
    /// addresses.
    function testBroadcastRefusesAStaleRecordedAddressBeforeAnyBroadcast() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        DeploySuite memory release = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();
        CloneNetworks memory clones = releaseNetworks(release);
        address derived = clones.networks[1].deployedAddress;
        address stale = address(uint160(derived) + 1);
        clones.networks[1].deployedAddress = stale;
        release = LibRainDeployCloneMechanism.withPayload(release, abi.encode(clones));

        Vm forkVm = localForkVmNeverBroadcasting();
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.UnexpectedDeployedAddress.selector, stale, derived));
        deploy.externalBroadcastSuite(forkVm, LibEncodableDeploySuite.encodable(release), bothNetworks(), 1);
    }

    /// A release cut when the repo supported Arbitrum One alone, with Polygon declared as an extended network,
    /// broadcast to Arbitrum One and Polygon, lands on each at its own address.
    function testBroadcastsADeclaredExtendedNetworkAtItsDeclaredAddress() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        deploy.recordFirstNetworkOnly();
        deploy.setExtendedNetworks(
            "testBroadcastsADeclaredExtendedNetworkAtItsDeclaredAddress", "per-network-clone@0_0_1", declaredPolygon()
        );
        vm.makePersistent(address(this));
        vm.makePersistent(address(deploy));

        DeploySuite memory release = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(release), (CloneNetworks));
        assertEq(clones.networks.length, 2);
        assertEq(clones.networks[0].chainId, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        assertEq(clones.networks[1].chainId, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        address arbitrumAddress = clones.networks[0].deployedAddress;
        address polygonAddress = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertEq(arbitrumAddress, perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID));
        assertEq(clones.networks[1].deployedAddress, polygonAddress);
        assertNotEq(arbitrumAddress, polygonAddress);

        string[] memory networks = bothNetworks();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.createSelectFork(networks[i]);
            vm.makePersistent(
                zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode)
            );
            vm.makePersistent(zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode));
            assertEq(arbitrumAddress.code.length, 0, networks[i]);
            assertEq(polygonAddress.code.length, 0, networks[i]);
        }

        (address[] memory deployed, uint256[] memory forkIds) =
            deploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(release), networks, 1);
        assertEq(deployed.length, 2);
        assertEq(forkIds.length, 2);
        assertEq(deployed[0], arbitrumAddress);
        assertEq(deployed[1], polygonAddress);

        vm.selectFork(forkIds[0]);
        assertEq(block.chainid, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        assertEq(arbitrumAddress.codehash, release.storedBytecodeHash);
        assertEq(MockCloneable(arbitrumAddress).sInitData(), abi.encode(PER_NETWORK_CLONE_ARBITRUM_ONE_ADMIN));
        assertEq(polygonAddress.code.length, 0);

        vm.selectFork(forkIds[1]);
        assertEq(block.chainid, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertEq(polygonAddress.codehash, release.storedBytecodeHash);
        assertEq(MockCloneable(polygonAddress).sInitData(), abi.encode(PER_NETWORK_CLONE_POLYGON_ADMIN));
        assertEq(arbitrumAddress.code.length, 0);
    }

    /// A release recording Arbitrum One alone, with Polygon declared as an extended network, broadcast to both
    /// networks by a repo whose current per-network clone has since moved to another factory, implementation and salt,
    /// puts Polygon's clone at its declared address, under the RELEASE's factory, implementation and salt.
    function testBroadcastsADeclaredExtendedNetworkUnderTheReleasesFactoryAndImplementation() external {
        UpgradedPerNetworkCloneDeploy deploy = new UpgradedPerNetworkCloneDeploy();
        deploy.recordFirstNetworkOnly();
        deploy.setExtendedNetworks(
            "testBroadcastsADeclaredExtendedNetworkUnderTheReleasesFactoryAndImplementation",
            "per-network-clone@0_0_1",
            declaredPolygon()
        );
        vm.makePersistent(address(this));
        vm.makePersistent(address(deploy));

        DeploySuite memory release = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(release), (CloneNetworks));
        assertEq(clones.networks.length, 2);
        assertEq(clones.networks[0].chainId, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        assertEq(clones.networks[1].chainId, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        CloneDeploy memory upgraded = upgradedPerNetworkClone();
        assertNotEq(upgraded.factory, clones.factory);
        assertNotEq(upgraded.implementation, clones.implementation);
        assertNotEq(upgraded.salt, clones.salt);

        address arbitrumAddress = clones.networks[0].deployedAddress;
        address polygonAddress = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        address upgradedPolygonAddress = upgradedPerNetworkCloneAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertNotEq(polygonAddress, upgradedPolygonAddress);

        string[] memory networks = bothNetworks();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.createSelectFork(networks[i]);
            vm.makePersistent(
                zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode)
            );
            vm.makePersistent(zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode));
            assertEq(polygonAddress.code.length, 0, networks[i]);
            assertEq(upgraded.factory.code.length, 0, networks[i]);
            assertEq(upgraded.implementation.code.length, 0, networks[i]);
        }

        (address[] memory deployed, uint256[] memory forkIds) =
            deploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(release), networks, 1);
        assertEq(deployed.length, 2);
        assertEq(deployed[0], arbitrumAddress);
        assertEq(deployed[1], polygonAddress);

        vm.selectFork(forkIds[1]);
        assertEq(block.chainid, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertEq(polygonAddress.codehash, release.storedBytecodeHash);
        assertEq(MockCloneable(polygonAddress).sInitData(), abi.encode(PER_NETWORK_CLONE_POLYGON_ADMIN));
        assertEq(upgradedPolygonAddress.code.length, 0);
    }

    /// A release recording Arbitrum One alone, broadcast with Polygon too, still has its stale
    /// recorded Arbitrum One address refused before any network is broadcast to.
    function testBroadcastRefusesAStaleRecordedAddressBesideAnUnrecordedNetworkBeforeAnyBroadcast() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        deploy.recordFirstNetworkOnly();
        deploy.setExtendedNetworks(
            "testBroadcastRefusesAStaleRecordedAddressBesideAnUnrecordedNetworkBeforeAnyBroadcast",
            "per-network-clone@0_0_1",
            declaredPolygon()
        );
        DeploySuite memory release = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(release), (CloneNetworks));
        address derived = clones.networks[0].deployedAddress;
        address stale = address(uint160(derived) + 1);
        clones.networks[0].deployedAddress = stale;
        release = LibRainDeployCloneMechanism.withPayload(release, abi.encode(clones));

        Vm forkVm = localForkVmNeverBroadcasting();
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.UnexpectedDeployedAddress.selector, stale, derived));
        deploy.externalBroadcastSuite(forkVm, LibEncodableDeploySuite.encodable(release), bothNetworks(), 1);
    }

    /// A release recording Arbitrum One alone, with Polygon declared at an address its init data does not derive, is
    /// refused before any network is forked, naming both addresses.
    function testBroadcastRefusesAMisdeclaredExtendedNetworkBeforeAnyFork() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        deploy.recordFirstNetworkOnly();
        DeploySuite memory release = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();
        ChainDeploy[] memory declared = declaredPolygon();
        address derived = declared[0].deployedAddress;
        declared[0].deployedAddress = address(0xdead);
        deploy.setExtendedNetworks(
            "testBroadcastRefusesAMisdeclaredExtendedNetworkBeforeAnyFork", "per-network-clone@0_0_1", declared
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                ExtendedNetworkAddressMismatch.selector,
                release.suite,
                PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
                derived,
                address(0xdead)
            )
        );
        deploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(release), bothNetworks(), 1);
        assertFalse(anyForkExists(), "a network was forked before the misdeclared one was refused");
    }

    /// A release recording Arbitrum One alone, with Polygon declared in the clone layer's config but absent from its
    /// extended networks record, is broadcast from the record alone: Polygon is refused as undeclared before any
    /// network is broadcast to.
    function testBroadcastRefusesADeclarationTheRecordDoesNotHoldBeforeAnyBroadcast() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        deploy.declareExtendedNetworks(
            "testBroadcastRefusesADeclarationTheRecordDoesNotHoldBeforeAnyBroadcast",
            "per-network-clone@0_0_1",
            declaredPolygon()
        );
        DeploySuite memory release =
            onlyFirstRecordedNetwork(deploy.externalSuiteByName("per-network-clone@0_0_1").lazy());

        Vm forkVm = localForkVmNeverBroadcasting();
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployClone.CloneNetworkUndeclared.selector, PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        deploy.externalBroadcastSuite(forkVm, LibEncodableDeploySuite.encodable(release), bothNetworks(), 1);
    }

    /// A release recording Arbitrum One alone is refused a broadcast to Polygon, which it does not declare, before any
    /// network is broadcast to.
    function testBroadcastRefusesAnUndeclaredUnrecordedNetworkBeforeAnyBroadcast() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        DeploySuite memory release =
            onlyFirstRecordedNetwork(deploy.externalSuiteByName("per-network-clone@0_0_1").lazy());

        Vm forkVm = localForkVmNeverBroadcasting();
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployClone.CloneNetworkUndeclared.selector, PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        deploy.externalBroadcastSuite(forkVm, LibEncodableDeploySuite.encodable(release), bothNetworks(), 1);
    }

    /// A release recording Arbitrum One alone, with Polygon declared at init data other than its own, lands on Polygon
    /// at the declared address with the declared data, not where its own data derives.
    function testBroadcastsAnExtendedNetworkAtItsDeclaredData() external {
        PerNetworkCloneDeploy deploy = new PerNetworkCloneDeploy();
        bytes memory declaredData = abi.encode(address(0xC4c4c4C4C4c4C4c4c4C4c4c4c4c4c4C4c4c4c4C4));
        CloneDeploy memory release = perNetworkCloneRelease();
        address declaredAddress = LibRainDeployClone.cloneDeployedAddress(
            CloneParams({
                factory: release.factory, implementation: release.implementation, data: declaredData, salt: release.salt
            })
        );
        address ownDataAddress = perNetworkCloneReleaseAddress(PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertNotEq(declaredAddress, ownDataAddress);
        ChainDeploy[] memory declared = new ChainDeploy[](1);
        declared[0] = ChainDeploy({
            chainId: PER_NETWORK_CLONE_POLYGON_CHAIN_ID, data: declaredData, deployedAddress: declaredAddress
        });
        deploy.recordFirstNetworkOnly();
        deploy.setExtendedNetworks(
            "testBroadcastsAnExtendedNetworkAtItsDeclaredData", "per-network-clone@0_0_1", declared
        );
        vm.makePersistent(address(this));
        vm.makePersistent(address(deploy));

        DeploySuite memory suite = deploy.externalSuiteByName("per-network-clone@0_0_1").lazy();

        string[] memory networks = bothNetworks();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.createSelectFork(networks[i]);
            vm.makePersistent(
                zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode)
            );
            vm.makePersistent(zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode));
            assertEq(declaredAddress.code.length, 0, networks[i]);
            assertEq(ownDataAddress.code.length, 0, networks[i]);
        }

        (address[] memory deployed, uint256[] memory forkIds) =
            deploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(suite), networks, 1);
        assertEq(deployed.length, 2);
        assertEq(deployed[1], declaredAddress);

        vm.selectFork(forkIds[1]);
        assertEq(block.chainid, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertEq(declaredAddress.codehash, suite.storedBytecodeHash);
        assertEq(MockCloneable(declaredAddress).sInitData(), declaredData);
        assertEq(ownDataAddress.code.length, 0);
    }

    /// A release recording Arbitrum One alone, under an implementation the repo no longer uses and with nothing
    /// declared, is refused the full set before any broadcast.
    function testBroadcastRefusesTheFullSetUnderAMovedImplementationBeforeAnyBroadcast() external {
        UpgradedPerNetworkCloneDeploy deploy = new UpgradedPerNetworkCloneDeploy();
        DeploySuite memory suite =
            onlyFirstRecordedNetwork(deploy.externalSuiteByName("per-network-clone@0_0_1").lazy());
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneNetworks));
        assertEq(clones.networks.length, 1);
        assertNotEq(clones.implementation, upgradedPerNetworkClone().implementation);

        Vm forkVm = localForkVmNeverBroadcasting();
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployClone.CloneNetworkUndeclared.selector, PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        deploy.externalBroadcastSuite(forkVm, LibEncodableDeploySuite.encodable(suite), bothNetworks(), 1);
    }

    /// A release declaring and recording Arbitrum One alone, under an implementation the repo no longer uses, is
    /// broadcast to Arbitrum One under its own implementation.
    function testBroadcastToTheRecordedSubsetUnderAMovedImplementation() external {
        UpgradedPerNetworkCloneDeploy deploy = new UpgradedPerNetworkCloneDeploy();
        vm.makePersistent(address(this));
        vm.makePersistent(address(deploy));

        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        DeploySuite memory suite =
            onlyFirstRecordedNetwork(deploy.externalSuiteByName("per-network-clone@0_0_1").lazy());
        suite.networks = networks;
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneNetworks));
        assertEq(clones.networks.length, 1);
        assertNotEq(clones.implementation, upgradedPerNetworkClone().implementation);

        vm.createSelectFork(networks[0]);
        vm.makePersistent(zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode));
        vm.makePersistent(zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode));
        address arbitrumAddress = clones.networks[0].deployedAddress;
        assertEq(arbitrumAddress.code.length, 0);

        (address[] memory deployed, uint256[] memory forkIds) =
            deploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(suite), networks, 1);
        assertEq(deployed.length, 1);
        assertEq(deployed[0], arbitrumAddress);
        vm.selectFork(forkIds[0]);
        assertEq(block.chainid, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        assertEq(arbitrumAddress.codehash, suite.storedBytecodeHash);
        assertEq(MockCloneable(arbitrumAddress).sInitData(), abi.encode(PER_NETWORK_CLONE_ARBITRUM_ONE_ADMIN));
    }

    /// A release declaring Polygon though the repo supports Arbitrum One alone, recording Arbitrum One alone, is
    /// refused a broadcast to Polygon as undeclared before any broadcast.
    function testBroadcastRefusesAReleasesDeclaredNetworkItDoesNotRecord() external {
        WideReleasePerNetworkCloneDeploy deploy = new WideReleasePerNetworkCloneDeploy();
        DeploySuite memory suite =
            onlyFirstRecordedNetwork(deploy.externalSuiteByName("per-network-clone@0_0_1").lazy());
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.POLYGON;

        Vm forkVm = localForkVmNeverBroadcasting();
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployClone.CloneNetworkUndeclared.selector, PER_NETWORK_CLONE_POLYGON_CHAIN_ID
            )
        );
        deploy.externalBroadcastSuite(forkVm, LibEncodableDeploySuite.encodable(suite), networks, 1);
    }
}
