// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {
    CLONE_ARTIFACT_PATH,
    CloneNetworks,
    CloneParams,
    LibRainDeployClone
} from "../../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {
    CLONE_MECHANISM,
    CLONE_PER_NETWORK_MECHANISM,
    LibRainDeployCloneMechanism,
    UnexpectedStoredDeployedAddress
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    DeploySuite,
    UnexpectedMechanismData,
    UnrecordedOnNetwork
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {
    LibRainDeployZoltuMechanism,
    ZOLTU_MECHANISM_ID
} from "rain-deploy-0.1.60/src/lib/LibRainDeployZoltuMechanism.sol";
import {LibRainDeployBeaconProxy} from "../../../src/lib/LibRainDeployBeaconProxy.sol";
import {BeaconState, BeaconTransition, ChainBeacon, DeployBeacon} from "../../../src/lib/LibRainDeployBeacon.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {MockBeaconProxyFactory} from "../../concrete/MockBeaconProxyFactory.sol";
import {MockOriginOwnedCloneable} from "../../concrete/MockOriginOwnedCloneable.sol";
import {LibBeaconProxyTest} from "../../lib/LibBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";
import {perNetworkCloneChainIds} from "../../abstract/PerNetworkCloneDeploys.sol";
import {
    exampleCloneDependencies,
    exampleCloneFactory,
    exampleCloneImplementation,
    exampleCloneNetworkDependencies
} from "../../abstract/ExampleCloneDeploys.sol";
import {ExampleCloneDeploy} from "../../concrete/ExampleCloneDeploy.sol";
import {ZoltuDeployOrAdopt} from "../../abstract/ZoltuDeployOrAdopt.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockCloneable} from "../../concrete/MockCloneable.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";
import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

/// @title LibRainDeployCloneMechanismBroadcastTest
/// @notice `deployAndBroadcast` through the example clone declaration, over clone, per-network clone, beacon proxy
/// and Zoltu suites.
contract LibRainDeployCloneMechanismBroadcastTest is ZoltuDeployOrAdopt {
    bytes32 constant TEST_SALT = 0x1122334455667788990011223344556677889900112233445566778899001122;

    bytes constant TEST_DATA = hex"deadbeefcafe0102030405060708090a0b0c0d0e0f";

    ExampleCloneDeploy internal sDeploy;

    function setUp() external {
        sDeploy = new ExampleCloneDeploy();
        vm.makePersistent(address(sDeploy));
    }

    function localClone(address factory, address implementation) internal pure returns (CloneParams memory) {
        return CloneParams({factory: factory, implementation: implementation, data: TEST_DATA, salt: TEST_SALT});
    }

    function cloneSuite(
        CloneParams memory clone,
        address recordedAddress,
        bytes32 codeHash,
        DeployDependency[] memory dependencies
    ) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            suite: "clone",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(clone.implementation)),
            storedDeployedAddress: recordedAddress,
            storedBytecodeHash: codeHash,
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_MECHANISM, abi.encode(clone))),
            networks: arbitrumAndPolygon(),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function exampleCloneNetworks() internal pure returns (CloneNetworks memory) {
        CloneNetworks memory clones = CloneNetworks({
            factory: exampleCloneFactory(),
            implementation: exampleCloneImplementation(),
            salt: TEST_SALT,
            networks: new ChainDeploy[](2)
        });
        clones.networks[0] =
            ChainDeploy({chainId: 42161, data: abi.encode(uint256(42161)), deployedAddress: address(0)});
        clones.networks[1] = ChainDeploy({chainId: 137, data: abi.encode(uint256(137)), deployedAddress: address(0)});
        for (uint256 i = 0; i < clones.networks.length; i++) {
            clones.networks[i].deployedAddress =
                LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, i));
        }
        return clones;
    }

    function perNetworkSuite(CloneNetworks memory clones) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            suite: "clone-per-network",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(clones.implementation)),
            storedDeployedAddress: address(0),
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(exampleCloneNetworkDependencies()),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, abi.encode(clones))),
            networks: arbitrumAndPolygon(),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function zoltuSuite(address recordedAddress) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            suite: "zoltu",
            creationCode: LibLazyBytes.inlined(type(MockCloneable).creationCode),
            storedDeployedAddress: recordedAddress,
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: "test/concrete/MockCloneable.sol:MockCloneable",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            networks: arbitrumAndPolygon(),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// `exampleCloneNetworks` as a release recording Arbitrum One alone, with Polygon declared as extended at the
    /// address its init data derives: the frozen suite `appendExtendedNetworks` gives.
    /// @return The frozen suite.
    function frozenExampleCloneNetworks() internal view returns (DeploySuite memory) {
        CloneNetworks memory clones = exampleCloneNetworks();
        ChainDeploy[] memory extended = new ChainDeploy[](1);
        extended[0] = clones.networks[1];
        clones.networks = new ChainDeploy[](1);
        clones.networks[0] = exampleCloneNetworks().networks[0];
        return LibRainDeployCloneMechanism.appendExtendedNetworks(perNetworkSuite(clones), extended);
    }

    /// A clone broadcast formats no verify command, even under a compiled artifact's path.
    function testCloneBroadcastPrintsNoVerifyCommand() external {
        address factory = LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneFactory).creationCode);
        address implementation = LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneable).creationCode);
        CloneParams memory clone = localClone(factory, implementation);
        address expected = LibRainDeployClone.cloneDeployedAddress(clone);
        DeploySuite memory suite = cloneSuite(
            clone, expected, LibRainDeployClone.cloneDeployedCodehash(implementation), exampleCloneDependencies()
        );
        suite.artifactPath = "test/concrete/MockCloneable.sol:MockCloneable";
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;

        LocalForkVm forkVm = new LocalForkVm();
        vm.expectCall(address(forkVm), abi.encodeWithSignature("toString(address)"), 0);
        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(forkVm)), networks, 1, LibEncodableDeploySuite.encodable(suite)
        );
        assertEq(deployed.length, 1);
        assertEq(deployed[0], expected);
        assertEq(deployed[0].code, LibRainDeployClone.cloneRuntimeCode(implementation));
    }

    /// A beacon proxy suite over a fresh factory and a beacon of `MockOriginOwnedCloneable`, seating `owner`, on
    /// Arbitrum One and Polygon, the factory and beacon declared external deployments of `sDeploy`.
    /// A beacon at a Zoltu-deployed `MockOriginOwnedCloneable` owned by this contract, declared on Arbitrum One and
    /// Polygon with its implementation as a release, so the broadcast's beacon checks pass.
    /// @return The beacon.
    function declaredOwnedBeacon() internal returns (address) {
        bytes memory creationCode = type(MockOriginOwnedCloneable).creationCode;
        address implementation = LibRainDeploy.etchAndDeployZoltu(vm, creationCode);
        address beacon = address(new UpgradeableBeacon(implementation, address(this)));
        vm.makePersistent(implementation, beacon);
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = DeploySuite({
            suite: "owned-implementation@0_0_1",
            creationCode: LibLazyBytes.inlined(creationCode),
            storedDeployedAddress: implementation,
            storedBytecodeHash: implementation.codehash,
            storedRuntimeCode: LibLazyBytes.inlined(implementation.code),
            artifactPath: "test/concrete/MockOriginOwnedCloneable.sol:MockOriginOwnedCloneable",
            dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
            mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData()),
            networks: arbitrumAndPolygon(),
            describedByMeta: LibLazyBytes.empty()
        });
        uint256[] memory chainIds = perNetworkCloneChainIds();
        ChainBeacon[] memory beacons = new ChainBeacon[](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            beacons[i] = ChainBeacon({
                chainId: chainIds[i],
                beacon: DeployBeacon({
                    beaconSuite: "",
                    beacon: beacon,
                    beaconCodeHash: beacon.codehash,
                    initial: BeaconState({implementation: "owned-implementation@0_0_1", owner: address(this)}),
                    transitions: new BeaconTransition[](0)
                })
            });
        }
        sDeploy.declareBeacons(LibEncodableDeploySuite.encodable(released), beacons);
        return beacon;
    }

    /// @param owner The owner the proxy's init data names.
    /// @return The suite.
    function ownedBeaconProxySuite(address owner) internal returns (DeploySuite memory) {
        address beacon = declaredOwnedBeacon();
        sDeploy.addExternalDeployment(LibExternalDeployments.deployedNow(beacon));
        address factory = address(new MockBeaconProxyFactory());
        sDeploy.addExternalDeployment(LibExternalDeployments.deployedNow(factory));
        DeploySuite memory suite = LibRainDeployCloneMechanism.beaconProxySuite(
            LibBeaconProxyTest.declared(
                "owned-beacon-proxy",
                factory,
                beacon,
                abi.encode(owner),
                false,
                TEST_SALT,
                LibBeaconProxyTest.runtimeOf(vm, beacon)
            ),
            perNetworkCloneChainIds()
        );
        suite.networks = arbitrumAndPolygon();
        return suite;
    }

    /// A beacon proxy broadcast that would seat the deploy key is refused on the network's fork, naming the network
    /// and the proxy's derived address.
    function testBeaconProxyBroadcastRefusesTheDeployKeySeated() external {
        DeploySuite memory suite = ownedBeaconProxySuite(vm.addr(1));
        address derived = sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 42161);
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        Vm forkVm = Vm(address(new LocalForkVm()));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployBeaconProxy.BeaconProxySeatsDeployKey.selector, LibRainDeploy.ARBITRUM_ONE, derived
            )
        );
        sDeploy.externalDeployAndBroadcast(forkVm, networks, 1, LibEncodableDeploySuite.encodable(suite));
    }

    /// A beacon proxy broadcast seating anyone but the deploy key deploys the proxy at its derived address.
    function testBeaconProxyBroadcastSeatsAnotherOwner(address owner) external {
        vm.assume(owner != vm.addr(1) && owner != address(0));
        DeploySuite memory suite = ownedBeaconProxySuite(owner);
        address derived = sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 42161);
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(new LocalForkVm())), networks, 1, LibEncodableDeploySuite.encodable(suite)
        );
        assertEq(deployed.length, 1);
        assertEq(deployed[0], derived);
        assertEq(MockOriginOwnedCloneable(derived).owner(), owner);
    }

    /// A per-network clone broadcast formats no verify command and no notice, even under a compiled artifact's path.
    function testPerNetworkBroadcastUnderACompiledArtifactPrintsNoVerifyCommand() external {
        LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneFactory).creationCode);
        address implementation = LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneable).creationCode);
        CloneNetworks memory clones = exampleCloneNetworks();
        DeploySuite memory frozen = frozenExampleCloneNetworks();
        frozen.storedBytecodeHash = LibRainDeployClone.cloneDeployedCodehash(implementation);
        frozen.artifactPath = "test/concrete/MockCloneable.sol:MockCloneable";
        LocalForkVm forkVm = new LocalForkVm();
        vm.expectCall(address(forkVm), abi.encodeWithSignature("toString(address)"), 0);
        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(forkVm)), arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(frozen)
        );
        assertEq(deployed.length, 2);
        assertEq(deployed[0], clones.networks[0].deployedAddress);
        assertEq(deployed[1], clones.networks[1].deployedAddress);
    }

    /// A release recording Arbitrum One alone, with Polygon declared at init data other than the declaration's, lands on
    /// Polygon at the declared address with the declared data, not where the declaration's data derives.
    function testBroadcastsAnExtendedNetworkAtItsDeclaredDataOffline() external {
        LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneFactory).creationCode);
        address implementation = LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneable).creationCode);
        CloneNetworks memory declaredNetworks = exampleCloneNetworks();
        CloneNetworks memory recorded = exampleCloneNetworks();
        recorded.networks = new ChainDeploy[](1);
        recorded.networks[0] = declaredNetworks.networks[0];
        ChainDeploy[] memory extended = new ChainDeploy[](1);
        extended[0] = ChainDeploy({chainId: 137, data: abi.encode(uint256(0xc4)), deployedAddress: address(0)});
        CloneNetworks memory declaredClones = exampleCloneNetworks();
        declaredClones.networks[1].data = extended[0].data;
        extended[0].deployedAddress =
            LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(declaredClones, 1));
        assertNotEq(extended[0].deployedAddress, declaredNetworks.networks[1].deployedAddress);
        DeploySuite memory frozen =
            LibRainDeployCloneMechanism.appendExtendedNetworks(perNetworkSuite(recorded), extended);
        frozen.storedBytecodeHash = LibRainDeployClone.cloneDeployedCodehash(implementation);

        (address[] memory deployed,) = sDeploy.externalDeployAndBroadcast(
            Vm(address(new LocalForkVm())), arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(frozen)
        );
        assertEq(deployed[1], extended[0].deployedAddress);
        assertEq(MockCloneable(deployed[1]).sInitData(), extended[0].data);
        assertEq(declaredNetworks.networks[1].deployedAddress.code.length, 0);
    }

    /// A release is refused a network it does not record before any fork rather than broadcast there.
    function testAReleaseIsRefusedANetworkItDoesNotRecordBeforeForking() external {
        CloneNetworks memory recorded = exampleCloneNetworks();
        recorded.networks = new ChainDeploy[](1);
        recorded.networks[0] = exampleCloneNetworks().networks[0];
        DeploySuite memory release = perNetworkSuite(recorded);

        vm.expectRevert(abi.encodeWithSelector(UnrecordedOnNetwork.selector, release.suite, 137));
        sDeploy.externalDeployAndBroadcast(vm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(release));
        assertFalse(anyForkExists());
    }

    /// A Zoltu broadcast under a compiled artifact path formats one verify command per network.
    function testZoltuBroadcastUnderACompiledArtifactPrintsVerifyCommands() external {
        LibRainDeploy.etchZoltuFactory(vm);
        DeploySuite memory suite = zoltuSuite(LibRainDeploy.zoltuAddress(type(MockCloneable).creationCode));
        suite.storedBytecodeHash = keccak256(type(MockCloneable).runtimeCode);
        string[] memory networks = arbitrumAndPolygon();
        LocalForkVm forkVm = new LocalForkVm();
        vm.expectCall(address(forkVm), abi.encodeWithSignature("toString(address)", suite.storedDeployedAddress), 2);
        sDeploy.externalDeployAndBroadcast(Vm(address(forkVm)), networks, 1, LibEncodableDeploySuite.encodable(suite));
    }

    function anyForkExists() internal returns (bool) {
        (bool forked,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", uint256(0)));
        return forked;
    }

    function walletsHold(address account) internal view returns (bool) {
        address[] memory wallets = vm.getWallets();
        for (uint256 i = 0; i < wallets.length; i++) {
            if (wallets[i] == account) {
                return true;
            }
        }
        return false;
    }

    function arbitrumAndPolygon() internal pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        return networks;
    }

    /// Key zero has no wallet, so `NoNetworks` proves the list is refused before the key, and a
    /// stale recorded address proves it is refused before the address check.
    function testNoNetworksRevertsBeforeTheKeyAndTheAddress() external {
        CloneParams memory clone = localClone(exampleCloneFactory(), exampleCloneImplementation());
        address stale = address(uint160(LibRainDeployClone.cloneDeployedAddress(clone)) + 1);
        DeploySuite memory staleClone = cloneSuite(clone, stale, bytes32(0), exampleCloneDependencies());

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
        sDeploy.externalDeployAndBroadcast(vm, new string[](0), 0, LibEncodableDeploySuite.encodable(staleClone));

        CloneNetworks memory clones = exampleCloneNetworks();
        clones.networks[0].deployedAddress = address(1);
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
        sDeploy.externalDeployAndBroadcast(
            vm, new string[](0), 0, LibEncodableDeploySuite.encodable(perNetworkSuite(clones))
        );

        DeploySuite memory staleZoltu = zoltuSuite(address(1));
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
        sDeploy.externalDeployAndBroadcast(vm, new string[](0), 0, LibEncodableDeploySuite.encodable(staleZoltu));
    }

    function testZoltuStaleRecordedAddressRevertsBeforeForking() external {
        address derived = LibRainDeploy.zoltuAddress(type(MockCloneable).creationCode);
        address stale = address(uint160(derived) + 1);
        DeploySuite memory suite = zoltuSuite(stale);

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.UnexpectedDeployedAddress.selector, stale, derived));
        sDeploy.externalDeployAndBroadcast(vm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(suite));
        assertFalse(anyForkExists());
    }

    function testCloneStaleRecordedAddressRevertsBeforeForking() external {
        CloneParams memory clone = localClone(exampleCloneFactory(), exampleCloneImplementation());
        address derived = LibRainDeployClone.cloneDeployedAddress(clone);
        address stale = address(uint160(derived) + 1);
        DeploySuite memory suite = cloneSuite(clone, stale, bytes32(0), exampleCloneDependencies());

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.UnexpectedDeployedAddress.selector, stale, derived));
        sDeploy.externalDeployAndBroadcast(vm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(suite));
        assertFalse(anyForkExists());
    }

    /// The SECOND network is staled, so a check of only the first passes it.
    function testPerNetworkStaleRecordedAddressRevertsBeforeForking() external {
        CloneNetworks memory clones = exampleCloneNetworks();
        address derived = clones.networks[1].deployedAddress;
        address stale = address(uint160(derived) + 1);
        clones.networks[1].deployedAddress = stale;
        DeploySuite memory suite = perNetworkSuite(clones);

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.UnexpectedDeployedAddress.selector, stale, derived));
        sDeploy.externalDeployAndBroadcast(vm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(suite));
        assertFalse(anyForkExists());
    }

    function testPerNetworkUndeclaredNetworkRevertsBeforeForking() external {
        string[] memory networks = new string[](3);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        networks[2] = LibRainDeploy.BASE;

        vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.CloneNetworkUndeclared.selector, 8453));
        sDeploy.externalDeployAndBroadcast(
            vm, networks, 1, LibEncodableDeploySuite.encodable(frozenExampleCloneNetworks())
        );
        assertFalse(anyForkExists());
    }

    function testPerNetworkDuplicateChainIdRevertsBeforeForking() external {
        CloneNetworks memory clones = exampleCloneNetworks();
        clones.networks[1].chainId = 42161;
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;

        vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.DuplicateCloneNetwork.selector, 42161));
        sDeploy.externalDeployAndBroadcast(vm, networks, 1, LibEncodableDeploySuite.encodable(perNetworkSuite(clones)));
        assertFalse(anyForkExists());
    }

    /// The Zoltu id followed by any payload is refused by the broadcast before any fork.
    /// @param payload The trailing payload.
    function testZoltuSuiteCarryingAPayloadIsRefusedBeforeForking(bytes memory payload) external {
        vm.assume(payload.length > 0);
        DeploySuite memory suite = zoltuSuite(LibRainDeploy.zoltuAddress(type(MockCloneable).creationCode));
        suite.mechanismData = LibLazyBytes.inlined(bytes.concat(abi.encode(ZOLTU_MECHANISM_ID), payload));

        vm.expectRevert(abi.encodeWithSelector(UnexpectedMechanismData.selector, suite.suite));
        sDeploy.externalDeployAndBroadcast(vm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(suite));
        assertFalse(anyForkExists());
    }

    /// A per-network suite that also carries a `storedDeployedAddress` is refused by the broadcast before any fork.
    function testPerNetworkSuiteCarryingAStoredAddressIsRefusedBeforeForking() external {
        DeploySuite memory suite = perNetworkSuite(exampleCloneNetworks());
        suite.storedDeployedAddress = address(1);

        vm.expectRevert(abi.encodeWithSelector(UnexpectedStoredDeployedAddress.selector, suite.suite, address(1)));
        sDeploy.externalDeployAndBroadcast(vm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(suite));
        assertFalse(anyForkExists());
    }

    /// A clone whose declared dependencies are in place on the fork is refused there by its own dependency check.
    function undeclaredRefusedOnTheFork(uint256 kept, uint256 undeclared) internal {
        address factory = LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneFactory).creationCode);
        address implementation = LibRainDeploy.etchAndDeployZoltu(vm, type(MockCloneable).creationCode);
        CloneParams memory clone = localClone(factory, implementation);
        DeployDependency[] memory dependencies = new DeployDependency[](1);
        dependencies[0] = exampleCloneDependencies()[kept];
        DeploySuite memory suite = cloneSuite(
            clone,
            LibRainDeployClone.cloneDeployedAddress(clone),
            LibRainDeployClone.cloneDeployedCodehash(implementation),
            dependencies
        );

        Vm forkVm = Vm(address(new LocalForkVm()));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployClone.CloneDependencyUndeclared.selector,
                exampleCloneDependencies()[undeclared].deployedAddress
            )
        );
        sDeploy.externalDeployAndBroadcast(forkVm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(suite));
    }

    function testCloneUndeclaredFactoryReverts() external {
        undeclaredRefusedOnTheFork(1, 0);
    }

    function testCloneUndeclaredImplementationReverts() external {
        undeclaredRefusedOnTheFork(0, 1);
    }

    /// The address derivation is structural, so a stale address is refused before any dependency is looked at.
    function testCloneStaleAddressRefusedBeforeTheDependencies() external {
        CloneParams memory clone = localClone(exampleCloneFactory(), exampleCloneImplementation());
        address derived = LibRainDeployClone.cloneDeployedAddress(clone);
        address stale = address(uint160(derived) + 1);
        DeploySuite memory suite = cloneSuite(clone, stale, bytes32(0), new DeployDependency[](0));

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.UnexpectedDeployedAddress.selector, stale, derived));
        sDeploy.externalDeployAndBroadcast(vm, arbitrumAndPolygon(), 1, LibEncodableDeploySuite.encodable(suite));
    }

    function testCloneChangedFactoryReverts() external {
        vm.makePersistent(address(this));
        vm.createSelectFork(LibRainDeploy.ARBITRUM_ONE);

        address factory = zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode);
        vm.makePersistent(factory);
        address implementation = zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode);
        vm.makePersistent(implementation);

        CloneParams memory clone = localClone(factory, implementation);
        DeployDependency[] memory dependencies = exampleCloneDependencies();
        dependencies[0].codeHash = keccak256(type(MockCloneable).runtimeCode);
        DeploySuite memory suite = cloneSuite(
            clone,
            LibRainDeployClone.cloneDeployedAddress(clone),
            LibRainDeployClone.cloneDeployedCodehash(implementation),
            dependencies
        );

        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.DependencyChanged.selector,
                LibRainDeploy.ARBITRUM_ONE,
                factory,
                keccak256(type(MockCloneable).runtimeCode),
                factory.codehash
            )
        );
        sDeploy.externalDeployAndBroadcast(vm, networks, 1, LibEncodableDeploySuite.encodable(suite));
    }

    function testCloneDeploysThenSkipsOnRerun() external {
        vm.makePersistent(address(this));
        vm.createSelectFork(LibRainDeploy.ARBITRUM_ONE);

        address factory = zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode);
        assertEq(factory, exampleCloneFactory());
        vm.makePersistent(factory);
        address implementation = zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode);
        assertEq(implementation, exampleCloneImplementation());
        vm.makePersistent(implementation);

        CloneParams memory clone = localClone(factory, implementation);
        address expected = LibRainDeployClone.cloneDeployedAddress(clone);
        bytes32 expectedCodeHash = LibRainDeployClone.cloneDeployedCodehash(implementation);
        DeploySuite memory suite = cloneSuite(clone, expected, expectedCodeHash, exampleCloneDependencies());

        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;

        assertEq(expected.code.length, 0);

        (address[] memory deployed,) =
            sDeploy.externalDeployAndBroadcast(vm, networks, 1, LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed[0], expected);
        assertEq(deployed[0].codehash, expectedCodeHash);
        assertEq(deployed[0].code, LibRainDeployClone.cloneRuntimeCode(implementation));

        vm.makePersistent(deployed[0]);
        (address[] memory again,) =
            sDeploy.externalDeployAndBroadcast(vm, networks, 1, LibEncodableDeploySuite.encodable(suite));
        assertEq(again[0], expected);
        assertEq(again[0].codehash, expectedCodeHash);
    }

    function testCloneReachesEveryNetworkAsTheRememberedKey() external {
        vm.makePersistent(address(this));
        string[] memory networks = arbitrumAndPolygon();

        CloneParams memory clone = localClone(exampleCloneFactory(), exampleCloneImplementation());
        address expected = LibRainDeployClone.cloneDeployedAddress(clone);
        bytes32 expectedCodeHash = LibRainDeployClone.cloneDeployedCodehash(exampleCloneImplementation());

        address deployer = vm.addr(1);
        assertFalse(walletsHold(deployer));

        for (uint256 i = 0; i < networks.length; i++) {
            vm.createSelectFork(networks[i]);
            address factory =
                zoltuDeployOrAdopt(type(MockCloneFactory).creationCode, type(MockCloneFactory).runtimeCode);
            assertEq(factory, exampleCloneFactory());
            address implementation =
                zoltuDeployOrAdopt(type(MockCloneable).creationCode, type(MockCloneable).runtimeCode);
            assertEq(implementation, exampleCloneImplementation());
            vm.makePersistent(factory);
            vm.makePersistent(implementation);
            assertEq(expected.code.length, 0, networks[i]);
        }

        DeploySuite memory suite = cloneSuite(clone, expected, expectedCodeHash, exampleCloneDependencies());
        (address[] memory deployed, uint256[] memory forkIds) =
            sDeploy.externalDeployAndBroadcast(vm, networks, 1, LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed.length, networks.length);
        assertEq(forkIds.length, networks.length);
        assertTrue(walletsHold(deployer));

        for (uint256 i = 0; i < forkIds.length; i++) {
            assertEq(deployed[i], expected);
            vm.selectFork(forkIds[i]);
            assertEq(expected.codehash, expectedCodeHash, networks[i]);
        }
    }
}
