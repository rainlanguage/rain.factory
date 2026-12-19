// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.62/src/lib/LibLazyBytes.sol";

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "rain-deploy-0.1.62/src/abstract/RainDeployVerifyChain.sol";
import {
    DerivedDeploy,
    LibRainDeploy,
    NetworkDependency,
    SupportedNetwork
} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";
import {MIGRATION_HEAD_GENESIS, Prerequisite} from "rain-deploy-0.1.62/src/interface/IMigrationRegistryV5.sol";
import {
    BeaconState,
    BeaconTransition,
    ChainBeacon,
    DeployBeacon,
    LibRainDeployBeacon
} from "../../../src/lib/LibRainDeployBeacon.sol";
import {LibRainDeployBeaconResolution} from "../../../src/lib/LibRainDeployBeaconResolution.sol";
import {
    BeaconNamedTwice,
    BeaconSeatedOwner,
    BeaconSuiteNotReleased,
    BeaconUnnamed
} from "../../../src/lib/LibRainDeployCloneOnChainChecks.sol";
import {BeaconDeclaredTwice, BeaconOnUncheckedNetwork} from "../../../src/lib/LibRainDeployBeaconDeclarationChecks.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {MockDeployableV2} from "../../concrete/MockDeployableV2.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {LibBeaconDeclarations} from "../../lib/LibBeaconDeclarations.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";
import {BeaconVerifyFixture} from "../../abstract/BeaconVerifyFixture.sol";
import {LocalForkBroadcast} from "../../abstract/LocalForkBroadcast.sol";

/// @title RainDeployVerifyChainBeaconTest
/// @notice The broadcast's check, on local forks, of each declared beacon against its network, state and
/// implementation suite.
contract RainDeployVerifyChainBeaconTest is BeaconVerifyFixture, RainDeployVerifyChain, LocalForkBroadcast {
    using LibBeaconDeclarations for ChainBeacon[];

    bytes32 constant ROLLBACK = keccak256("rollback");

    function applyMigration() internal {
        applyMigration(MIGRATION, MIGRATION_HEAD_GENESIS);
    }

    function applyMigration(bytes32 migration, bytes32 head) internal {
        LibBeaconTest.applyMigration(vm, WRITER, NAMESPACE, migration, head);
    }

    function rollingBack() internal view returns (DeployBeacon memory) {
        DeployBeacon memory beacon = migrating("beacon-upgrade@0_0_1", OWNER);
        BeaconTransition[] memory transitions = new BeaconTransition[](2);
        transitions[0] = beacon.transitions[0];
        transitions[1] = BeaconTransition({
            migration: Prerequisite({writer: WRITER, namespace: NAMESPACE, migration: ROLLBACK}),
            state: BeaconState({implementation: "beacon-implementation@0_0_1", owner: NEW_OWNER})
        });
        beacon.transitions = transitions;
        return beacon;
    }

    function upgradeAndHandOver() internal {
        vm.startPrank(OWNER);
        UpgradeableBeacon(sBeacon).upgradeTo(sUpgrade);
        UpgradeableBeacon(sBeacon).transferOwnership(NEW_OWNER);
        vm.stopPrank();
    }

    /// Broadcasts the second released suite, which no beacon check depends on, to `networks` on local forks.
    function externalBroadcastOn(SupportedNetwork[] memory networks) external {
        DeploySuite memory carrier = releasedSuites()[1];
        carrier.networks = LibRainDeploy.networkNames(networks);
        this.externalBroadcastLocally(LibEncodableDeploySuite.encodable(carrier), carrier.networks);
    }

    function externalBroadcastOnSupportedNetworks() external {
        this.externalBroadcastOn(LibRainDeploy.declaredNetworkConfigs(declaration().networks));
    }

    function expectUnexpected(uint256 index, address expected, address actual) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.UnexpectedResolvedAddress.selector,
                LibRainDeploy.ARBITRUM_ONE,
                sBeacon,
                index,
                expected,
                actual
            )
        );
    }

    function testChainGroupPassesABeaconAtItsInitialState() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        this.externalBroadcastOn(arbitrum());
    }

    function testChainGroupChecksABeaconOnTheFirstNetworkWithoutSuites() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", NEW_OWNER));
        expectUnexpected(1, NEW_OWNER, OWNER);
        this.externalBroadcastOn(networksNamed(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE));
    }

    function testChainGroupChecksEachNetworksOwnBeacons() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeployBeacon memory missing = declared("beacon-implementation@0_0_1", OWNER);
        missing.beacon = address(0xBEAC0);
        sBeacons.declare(8453, missing);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.BASE, address(0xBEAC0))
        );
        this.externalBroadcastOn(networksNamed(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE));
    }

    function atASecondBeacon(address owner) internal returns (DeployBeacon memory) {
        DeployBeacon memory beacon = declared("beacon-implementation@0_0_1", owner);
        beacon.beacon = address(new UpgradeableBeacon(sImplementation, OWNER));
        vm.makePersistent(beacon.beacon);
        return beacon;
    }

    function testChainGroupChecksEveryBeaconOnANetwork() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeployBeacon memory second = atASecondBeacon(NEW_OWNER);
        sBeacons.declare(42161, second);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.UnexpectedResolvedAddress.selector,
                LibRainDeploy.ARBITRUM_ONE,
                second.beacon,
                1,
                NEW_OWNER,
                OWNER
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testABeaconBeforeAValidOneOnItsNetworkIsChecked() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", NEW_OWNER));
        sBeacons.declare(42161, atASecondBeacon(OWNER));
        expectUnexpected(1, NEW_OWNER, OWNER);
        this.externalBroadcastOn(arbitrum());
    }

    function testEachBeaconOnANetworkIsCheckedAtItsOwnImplementation() external {
        address second = address(new UpgradeableBeacon(sUpgrade, OWNER));
        vm.makePersistent(second);
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeployBeacon memory other = declared("beacon-upgrade@0_0_1", OWNER);
        other.beacon = second;
        sBeacons.declare(42161, other);
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconMustPointAtTheDeclaredSuitesAddress() external {
        sBeacons.declare(42161, declared("beacon-upgrade@0_0_1", OWNER));
        expectUnexpected(0, sUpgrade, sImplementation);
        this.externalBroadcastOn(arbitrum());
    }

    function testUnknownImplementationSuiteIsRefused() external {
        sBeacons.declare(42161, declared("no-such-suite", OWNER));
        vm.expectRevert(abi.encodeWithSelector(BeaconSuiteNotReleased.selector, "no-such-suite"));
        this.externalBroadcastOn(arbitrum());
    }

    function testUnknownImplementationSuiteInALaterStateIsRefused() external {
        sBeacons.declare(42161, migrating("no-such-suite", OWNER));
        vm.expectRevert(abi.encodeWithSelector(BeaconSuiteNotReleased.selector, "no-such-suite"));
        this.externalBroadcastOn(arbitrum());
    }

    function testImplementationSuitesMissingDependencyIsRefused() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        vm.etch(DEPENDENCY, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.ARBITRUM_ONE, DEPENDENCY)
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testImplementationSuitesChangedDependencyIsRefused() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        vm.etch(DEPENDENCY, hex"01");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.DependencyChanged.selector,
                LibRainDeploy.ARBITRUM_ONE,
                DEPENDENCY,
                keccak256(DEPENDENCY_CODE),
                keccak256(hex"01")
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testAppliedStatesDependencyIsChecked() external {
        DeployBeacon memory beacon = migrating("beacon-implementation@0_0_1", OWNER);
        beacon.initial.implementation = "beacon-upgrade@0_0_1";
        sBeacons.declare(42161, beacon);
        applyMigration();
        vm.etch(DEPENDENCY, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.ARBITRUM_ONE, DEPENDENCY)
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testEachImplementationIsHeldToItsOwnDependencies() external {
        DeployBeacon memory beacon = declared("beacon-upgrade@0_0_1", OWNER);
        beacon.beacon = address(new UpgradeableBeacon(sUpgrade, OWNER));
        vm.makePersistent(beacon.beacon);
        sBeacons.declare(42161, beacon);
        vm.etch(DEPENDENCY, hex"");
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconsSharingAnImplementationPassOnEveryNetwork() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        sBeacons.declare(8453, declared("beacon-implementation@0_0_1", OWNER));
        this.externalBroadcastOn(networksNamed(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE));
    }

    function testImplementationSuiteWithoutCodeIsNotDeployed() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        vm.etch(sImplementation, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.ARBITRUM_ONE, sImplementation
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testImplementationSuiteMustHaveItsDerivedCode() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        bytes32 derived = sImplementation.codehash;
        vm.etch(sImplementation, type(MockDeployable).runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                sImplementation,
                derived,
                sUpgrade.codehash
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testUnappliedMigrationExpectsTheInitialState() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", NEW_OWNER));
        this.externalBroadcastOn(arbitrum());
    }

    function testChainAheadOfTheRegistryIsRefused() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", NEW_OWNER));
        upgradeAndHandOver();
        expectUnexpected(0, sImplementation, sUpgrade);
        this.externalBroadcastOn(arbitrum());
    }

    function testAppliedMigrationExpectsItsTransition() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", NEW_OWNER));
        applyMigration();
        upgradeAndHandOver();
        vm.etch(sImplementation, hex"");
        this.externalBroadcastOn(arbitrum());
    }

    function testAppliedUpgradeMissingFromTheChainIsRefused() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", OWNER));
        applyMigration();
        expectUnexpected(0, sUpgrade, sImplementation);
        this.externalBroadcastOn(arbitrum());
    }

    function testAppliedHandOverMissingFromTheChainIsRefused() external {
        sBeacons.declare(42161, migrating("beacon-implementation@0_0_1", NEW_OWNER));
        applyMigration();
        expectUnexpected(1, NEW_OWNER, OWNER);
        this.externalBroadcastOn(arbitrum());
    }

    function testAppliedUpgradeChecksTheUpgradedSuiteIsLive() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", NEW_OWNER));
        applyMigration();
        upgradeAndHandOver();
        vm.etch(sUpgrade, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.ARBITRUM_ONE, sUpgrade)
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testChainGroupChecksABeaconOnlyOnALaterNetworkWithoutSuites() external {
        sBeacons.declare(8453, declared("beacon-implementation@0_0_1", NEW_OWNER));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.UnexpectedResolvedAddress.selector, LibRainDeploy.BASE, sBeacon, 1, NEW_OWNER, OWNER
            )
        );
        this.externalBroadcastOn(networksNamed(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE));
    }

    function testBeaconOnAnUncheckedCatalogueNetworkIsRefused() external {
        supportOnly(LibRainDeploy.ARBITRUM_ONE, "");
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        sBeacons.declare(1, declared("beacon-implementation@0_0_1", OWNER));
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(abi.encodeWithSelector(BeaconOnUncheckedNetwork.selector, 1, 1));
        this.externalBroadcastOnSupportedNetworks();
    }

    function testBeaconOnAChainIdOutsideTheCatalogueIsRefused() external {
        sBeacons.declare(42162, declared("beacon-implementation@0_0_1", OWNER));
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(abi.encodeWithSelector(BeaconOnUncheckedNetwork.selector, 42162, 0));
        this.externalBroadcastOnSupportedNetworks();
    }

    function testOneDeclarationSharedByTwoChainsResolvesOnEach() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        sBeacons.declare(8453, bySuite("beacon@0_0_1", NEW_OWNER));
        sShareFirstBeacon = true;
        this.externalBroadcastOn(networksNamed(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE));
    }

    function testBeaconsOnEveryCheckedNetworkAreAccepted() external {
        supportOnly(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE);
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        sBeacons.declare(8453, declared("beacon-implementation@0_0_1", OWNER));
        this.externalBroadcastOnSupportedNetworks();
    }

    function testBeaconNamedBySuitePassesAtItsDerivedAddress() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconNamedBySuiteIsReadAtItsDerivedAddress() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        vm.prank(OWNER);
        UpgradeableBeacon(sSuiteBeacon).transferOwnership(NEW_OWNER);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.UnexpectedResolvedAddress.selector,
                LibRainDeploy.ARBITRUM_ONE,
                sSuiteBeacon,
                1,
                OWNER,
                NEW_OWNER
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconSuiteSeatingAnotherOwnerIsRefusedBeforeForking() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", NEW_OWNER));
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(abi.encodeWithSelector(BeaconSeatedOwner.selector, 42161, 0, abi.encode(OWNER)));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconSuiteMustHaveItsDerivedCode() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        bytes32 derived = sSuiteBeacon.codehash;
        vm.etch(sSuiteBeacon, type(MockDeployable).runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                sSuiteBeacon,
                derived,
                sUpgrade.codehash
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconSuitesMissingDependencyIsRefused() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        vm.etch(BEACON_DEPENDENCY, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.MissingDependency.selector, LibRainDeploy.ARBITRUM_ONE, BEACON_DEPENDENCY
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testUnknownBeaconSuiteIsRefused() external {
        sBeacons.declare(42161, bySuite("no-such-suite", OWNER));
        vm.expectRevert(abi.encodeWithSelector(BeaconSuiteNotReleased.selector, "no-such-suite"));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconNamedBySuiteAndAddressIsRefused() external {
        DeployBeacon memory beacon = bySuite("beacon@0_0_1", OWNER);
        beacon.beacon = sSuiteBeacon;
        sBeacons.declare(42161, beacon);
        vm.expectRevert(abi.encodeWithSelector(BeaconNamedTwice.selector, 42161, 0));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconNamedBySuiteAndCodeHashIsRefused() external {
        DeployBeacon memory beacon = bySuite("beacon@0_0_1", OWNER);
        beacon.beaconCodeHash = sSuiteBeacon.codehash;
        sBeacons.declare(42161, beacon);
        vm.expectRevert(abi.encodeWithSelector(BeaconNamedTwice.selector, 42161, 0));
        this.externalBroadcastOn(arbitrum());
    }

    function testUnnamedBeaconIsRefused() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeployBeacon memory unnamed = declared("beacon-implementation@0_0_1", OWNER);
        unnamed.beacon = address(0);
        unnamed.beaconCodeHash = bytes32(0);
        sBeacons.declare(42161, unnamed);
        vm.expectRevert(abi.encodeWithSelector(BeaconUnnamed.selector, 42161, 1));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconNamedByAddressAloneIsRefused() external {
        DeployBeacon memory beacon = declared("beacon-implementation@0_0_1", OWNER);
        beacon.beaconCodeHash = bytes32(0);
        sBeacons.declare(42161, beacon);
        vm.expectRevert(abi.encodeWithSelector(BeaconUnnamed.selector, 42161, 0));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconNamedByCodeHashAloneIsRefused() external {
        DeployBeacon memory beacon = declared("beacon-implementation@0_0_1", OWNER);
        beacon.beacon = address(0);
        sBeacons.declare(42161, beacon);
        vm.expectRevert(abi.encodeWithSelector(BeaconUnnamed.selector, 42161, 0));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconNamedTwiceBehindAValidBeaconReportsItsIndex() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeployBeacon memory twice = bySuite("beacon@0_0_1", OWNER);
        twice.beacon = sSuiteBeacon;
        sBeacons.declare(42161, twice);
        vm.expectRevert(abi.encodeWithSelector(BeaconNamedTwice.selector, 42161, 1));
        this.externalBroadcastOn(arbitrum());
    }

    function testNarrowedCheckAcceptsABeaconOnAnotherSupportedNetwork() external {
        supportOnly(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE);
        sBeacons.declare(8453, declared("beacon-implementation@0_0_1", NEW_OWNER));
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        this.externalBroadcastOn(arbitrum());
    }

    function testTransitionsAppliedInDeclaredOrderExpectTheLatest() external {
        sBeacons.declare(42161, rollingBack());
        applyMigration();
        vm.warp(block.timestamp + 1);
        applyMigration(ROLLBACK, MIGRATION);
        vm.prank(OWNER);
        UpgradeableBeacon(sBeacon).transferOwnership(NEW_OWNER);
        this.externalBroadcastOn(arbitrum());
    }

    function testTransitionsAppliedInDeclaredOrderHoldTheLatestNotTheInitialState() external {
        sBeacons.declare(42161, rollingBack());
        applyMigration();
        vm.warp(block.timestamp + 1);
        applyMigration(ROLLBACK, MIGRATION);
        expectUnexpected(1, NEW_OWNER, OWNER);
        this.externalBroadcastOn(arbitrum());
    }

    function testTransitionsAppliedOutOfDeclaredOrderAreRefusedOnTheNetwork() external {
        sBeacons.declare(42161, rollingBack());
        applyMigration(ROLLBACK, MIGRATION_HEAD_GENESIS);
        vm.warp(block.timestamp + 1);
        applyMigration(MIGRATION, ROLLBACK);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployBeacon.BeaconTransitionsOutOfOrder.selector, LibRainDeploy.ARBITRUM_ONE, sBeacon, 1
            )
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testMalformedTransitionMigrationIsRefusedBeforeForking() external {
        DeployBeacon memory beacon = migrating("beacon-upgrade@0_0_1", OWNER);
        beacon.transitions[0].migration.writer = address(0);
        sBeacons.declare(42161, beacon);
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeployBeacon.BeaconTransitionMigrationUnnamed.selector, 42161, sBeacon, 0)
        );
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconDeclaredTwiceOnANetworkIsRefusedBeforeForking() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", NEW_OWNER));
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);
        vm.expectRevert(abi.encodeWithSelector(BeaconDeclaredTwice.selector, 42161, 1));
        this.externalBroadcastOn(arbitrum());
    }

    function testBeaconNamedBySuiteAndAgainByItsAddressIsDeclaredTwice() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        DeployBeacon memory again = declared("beacon-implementation@0_0_1", OWNER);
        again.beacon = sSuiteBeacon;
        again.beaconCodeHash = sSuiteBeacon.codehash;
        sBeacons.declare(42161, again);
        vm.expectRevert(abi.encodeWithSelector(BeaconDeclaredTwice.selector, 42161, 1));
        this.externalBroadcastOn(arbitrum());
    }

    function externalDeriveUnlessResolved(EncodableDeploySuite memory suiteEncoded, SupportedNetwork[] memory networks)
        external
        returns (DerivedDeploy memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        DeployDeclaration memory d = declaration();
        LibRainDeployBeaconResolution.resolveBeacons(d, networks);
        suite.networks = LibRainDeploy.networkNames(networks);
        return deriveDeployment(d, LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function testSuiteWithAResolvedKeyButOtherCodeIsDerivedAfresh() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeploySuite memory other = LibBeaconTest.zoltuSuite(
            "beacon-implementation@0_0_1",
            type(MockDeployable).creationCode,
            type(MockDeployable).runtimeCode,
            "test/concrete/MockDeployable.sol:MockDeployable"
        );
        vm.expectCall(
            LibRainDeploy.ZOLTU_FACTORY, type(MockDeployableV2).creationCode, uint64(supportedNetworks().length)
        );
        vm.expectCall(LibRainDeploy.ZOLTU_FACTORY, type(MockDeployable).creationCode, 1);
        DerivedDeploy memory derived =
            this.externalDeriveUnlessResolved(LibEncodableDeploySuite.encodable(other), arbitrum());
        assertEq(derived.bytecodeHashes[0], keccak256(type(MockDeployable).runtimeCode));
    }

    function testSuiteWithAResolvedKeyButOtherDependenciesIsDerivedAfresh() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeploySuite memory other = releasedSuites()[0];
        NetworkDependency[] memory dependencies = other.dependencies.get();
        dependencies[0].dependency.codeHash = keccak256(hex"03");
        other.dependencies = LibLazyBytes.inlined(dependencies);
        vm.etch(dependencies[0].dependency.deployedAddress, hex"03");
        vm.expectCall(
            LibRainDeploy.ZOLTU_FACTORY, type(MockDeployableV2).creationCode, uint64(supportedNetworks().length + 1)
        );
        this.externalDeriveUnlessResolved(LibEncodableDeploySuite.encodable(other), arbitrum());
    }

    // No fork: the subjects are local and persistent.
    function externalCheckBeaconsOnNetwork(SupportedNetwork[] memory networks, uint256 networkIndex) external {
        DeployDeclaration memory d = declaration();
        LibRainDeployBeaconResolution.checkNetworks(d, networks);
        LibRainDeployBeaconResolution.checkNetwork(d, networks[networkIndex].name, networks[networkIndex].chainId);
    }

    function testAppliedMigrationExpectsItsTransitionOffline() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", NEW_OWNER));
        applyMigration();
        upgradeAndHandOver();
        vm.etch(sImplementation, hex"");
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testAppliedUpgradeChecksTheUpgradedSuiteIsLiveOffline() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", NEW_OWNER));
        applyMigration();
        upgradeAndHandOver();
        vm.etch(sUpgrade, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.ARBITRUM_ONE, sUpgrade)
        );
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testAppliedStatesDependencyIsCheckedOffline() external {
        DeployBeacon memory beacon = migrating("beacon-implementation@0_0_1", OWNER);
        beacon.initial.implementation = "beacon-upgrade@0_0_1";
        sBeacons.declare(42161, beacon);
        applyMigration();
        vm.etch(DEPENDENCY, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.ARBITRUM_ONE, DEPENDENCY)
        );
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testAppliedUpgradeMissingFromTheChainIsRefusedOffline() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", OWNER));
        applyMigration();
        expectUnexpected(0, sUpgrade, sImplementation);
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testTransitionsAppliedInDeclaredOrderHoldTheLatestNotTheInitialStateOffline() external {
        sBeacons.declare(42161, rollingBack());
        applyMigration();
        vm.warp(block.timestamp + 1);
        applyMigration(ROLLBACK, MIGRATION);
        expectUnexpected(1, NEW_OWNER, OWNER);
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testUnappliedMigrationExpectsTheInitialStateOffline() external {
        sBeacons.declare(42161, migrating("beacon-upgrade@0_0_1", NEW_OWNER));
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testBeaconNamedBySuitePassesAtItsDerivedAddressOffline() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testBeaconSuitesMissingDependencyIsRefusedOffline() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        vm.etch(BEACON_DEPENDENCY, hex"");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.MissingDependency.selector, LibRainDeploy.ARBITRUM_ONE, BEACON_DEPENDENCY
            )
        );
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testABeaconOnAnotherNetworkIsNotCheckedOnThisOneOffline() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", NEW_OWNER));
        this.externalCheckBeaconsOnNetwork(networksNamed(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE), 1);
        expectUnexpected(1, NEW_OWNER, OWNER);
        this.externalCheckBeaconsOnNetwork(networksNamed(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE), 0);
    }

    function testEveryBeaconOnANetworkIsCheckedOffline() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        DeployBeacon memory missing = declared("beacon-implementation@0_0_1", OWNER);
        missing.beacon = address(0xBEAC0);
        sBeacons.declare(42161, missing);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.ARBITRUM_ONE, address(0xBEAC0)
            )
        );
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }

    function testBeaconSuiteWithAResolvedKeyButOtherCodeIsDerivedAfresh() external {
        sBeacons.declare(42161, bySuite("beacon@0_0_1", OWNER));
        DeploySuite memory other = LibBeaconTest.zoltuSuite(
            "beacon@0_0_1",
            type(MockDeployable).creationCode,
            type(MockDeployable).runtimeCode,
            "test/concrete/MockDeployable.sol:MockDeployable"
        );
        vm.expectCall(LibRainDeploy.ZOLTU_FACTORY, type(MockDeployable).creationCode, 1);
        DerivedDeploy memory derived =
            this.externalDeriveUnlessResolved(LibEncodableDeploySuite.encodable(other), arbitrum());
        assertEq(derived.bytecodeHashes[0], keccak256(type(MockDeployable).runtimeCode));
    }

    function testImplementationSuiteMustHaveItsDerivedCodeOffline() external {
        sBeacons.declare(42161, declared("beacon-implementation@0_0_1", OWNER));
        bytes32 derived = sImplementation.codehash;
        vm.etch(sImplementation, type(MockDeployable).runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                sImplementation,
                derived,
                sUpgrade.codehash
            )
        );
        this.externalCheckBeaconsOnNetwork(arbitrum(), 0);
    }
}
