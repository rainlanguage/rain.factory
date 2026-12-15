// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {ERC1967Utils} from "@openzeppelin-contracts-5.7.0/proxy/ERC1967/ERC1967Utils.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.61/src/lib/LibRainDeployZoltuMechanism.sol";
import {
    CLONE_ARTIFACT_PATH,
    CloneNetworks,
    CloneParams,
    LibRainDeployClone
} from "../../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {
    BEACON_PROXY_ARTIFACT_PATH,
    BeaconProxyDeploy,
    LibRainDeployBeaconProxy
} from "../../../src/lib/LibRainDeployBeaconProxy.sol";
import {
    BEACON_PROXY_MECHANISM,
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    CLONE_MECHANISM,
    CLONE_PER_NETWORK_MECHANISM,
    CloneCreationCodeMismatch,
    CloneDataAmbiguous,
    ExtendedNetworksUnexpected,
    ExtendedNetworkUnfrozen,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {ExampleCloneDeploy} from "../../concrete/ExampleCloneDeploy.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockBeaconProxyFactory} from "../../concrete/MockBeaconProxyFactory.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";
import {MockStorageReadingBeaconProxyFactory} from "../../concrete/MockStorageReadingBeaconProxyFactory.sol";
import {
    perNetworkCloneChainIds,
    perNetworkCloneInitData,
    perNetworkCloneNetworks
} from "../../abstract/PerNetworkCloneDeploys.sol";
import {LibBeaconProxyTest} from "../../lib/LibBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";
import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLocalDeployContexts} from "../../lib/LibLocalDeployContexts.sol";
import {LibNetworkDependencies} from "../../lib/LibNetworkDependencies.sol";
import {LibLazyBytes} from "rain-deploy-0.1.61/src/lib/LibLazyBytes.sol";

/// @title LibRainDeployCloneMechanismBeaconProxyTest
/// @notice The BEACON_PROXY mechanisms as `LibRainDeployCloneMechanism` reads them, directly and through the
/// example clone declaration: the suite, the address and step dispatch, and the local deploy.
contract LibRainDeployCloneMechanismBeaconProxyTest is Test {
    bytes32 constant TEST_SALT = 0x1122334455667788990011223344556677889900112233445566778899001122;

    bytes constant TEST_DATA = hex"deadbeefcafe0102030405060708090a0b0c0d0e0f";

    ExampleCloneDeploy internal sDeploy;

    EncodableExternalDeployment[] internal sExternalDeployments;

    function setUp() external {
        sDeploy = new ExampleCloneDeploy();
    }

    /// Declares `deployed`, with the code it holds now, as an external deployment here and of `sDeploy`.
    /// @return `deployed`.
    function declareExternal(address deployed) internal returns (address) {
        EncodableExternalDeployment memory deployment = LibExternalDeployments.deployedNow(deployed);
        sExternalDeployments.push(deployment);
        sDeploy.addExternalDeployment(deployment);
        return deployed;
    }

    /// @return A declaration of only the external deployments declared here.
    function externalsOnly() internal view returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibExternalDeployments.add(d, sExternalDeployments);
        return d;
    }

    /// A beacon proxy over a fresh factory and a fresh beacon, both declared as its dependencies.
    /// @param initDataPerNetwork Whether the init data is per network.
    /// @return The declaration.
    function declaredBeaconProxy(bool initDataPerNetwork) internal returns (BeaconProxyDeploy memory) {
        address beacon = declareExternal(address(new UpgradeableBeacon(address(new MockCloneableV2()), address(this))));
        return LibBeaconProxyTest.declared(
            "beacon-proxy",
            declareExternal(address(new MockBeaconProxyFactory())),
            beacon,
            TEST_DATA,
            initDataPerNetwork,
            TEST_SALT,
            LibBeaconProxyTest.runtimeOf(vm, beacon)
        );
    }

    /// @param proxy The declaration.
    /// @param chainIds The chain ids to build it for.
    /// @return The declaration.
    function declaredSuiteOf(BeaconProxyDeploy memory proxy, uint256[] memory chainIds)
        internal
        view
        returns (DeploySuite memory)
    {
        return LibRainDeployCloneMechanism.beaconProxySuite(proxy, chainIds);
    }

    /// @param proxy The declaration.
    /// @param chainIds The chain ids to build it for.
    /// @return The declaration's suite, on Arbitrum One and Polygon.
    function suiteOf(BeaconProxyDeploy memory proxy, uint256[] memory chainIds)
        internal
        view
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = declaredSuiteOf(proxy, chainIds);
        suite.networks = perNetworkCloneNetworks();
        return suite;
    }

    /// @param suite A per-network suite.
    /// @return Its payload as `CloneNetworks`.
    function networksOf(DeploySuite memory suite) internal view returns (CloneNetworks memory) {
        return abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneNetworks));
    }

    /// @param data The one init data for every network, set beside per-network init data.
    /// @return The declaration over `perNetworkCloneChainIds()`.
    function externalPerNetworkSuiteWithData(bytes memory data) external returns (EncodableDeploySuite memory) {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(true);
        proxy.data = data;
        return LibEncodableDeploySuite.encodable(declaredSuiteOf(proxy, perNetworkCloneChainIds()));
    }

    /// Runs a suite's step through the declaration on a local Arbitrum One fork, as this contract.
    /// @param suite The suite whose step is run.
    /// @return The address the step reports.
    function runDeployStep(DeploySuite memory suite) internal returns (address) {
        return sDeploy.externalRunDeployStep(
            Vm(address(new LocalForkVm())),
            LibEncodableDeploySuite.encodable(suite),
            LibRainDeploy.ARBITRUM_ONE,
            address(this),
            sDeploy.externalDeployStepData(LibEncodableDeploySuite.encodable(suite), 42161)
        );
    }

    /// Every field of a one-data beacon proxy declaration is the beacon proxy derivation's, its mechanism data tagged
    /// `BEACON_PROXY_MECHANISM` over the params.
    function testBeaconProxySuiteDerivesEveryField() external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(false);
        CloneParams memory params =
            CloneParams({factory: proxy.factory, implementation: proxy.beacon, data: proxy.data, salt: proxy.salt});
        DeploySuite memory declaredSuite = declaredSuiteOf(proxy, perNetworkCloneChainIds());

        assertEq(declaredSuite.suite, proxy.suite);
        assertEq(declaredSuite.creationCode.get(), LibRainDeployBeaconProxy.beaconProxyCreationCode(proxy.beacon));
        assertEq(declaredSuite.storedDeployedAddress, LibRainDeployBeaconProxy.beaconProxyDeployedAddress(params));
        assertEq(declaredSuite.storedRuntimeCode.get(), proxy.runtimeCode);
        assertEq(declaredSuite.storedBytecodeHash, keccak256(proxy.runtimeCode));
        assertEq(declaredSuite.artifactPath, BEACON_PROXY_ARTIFACT_PATH);
        assertEq(LibRainDeployCloneMechanism.mechanismTag(declaredSuite.mechanismData.get()), BEACON_PROXY_MECHANISM);
        assertEq(declaredSuite.mechanismData.get(), abi.encode(BEACON_PROXY_MECHANISM, abi.encode(params)));
        assertEq(LibRainDeployCloneMechanism.payload(declaredSuite), abi.encode(params));
        assertEq(abi.encode(declaredSuite.dependencies.get()), abi.encode(proxy.dependencies));
        string[] memory networks = LibRainDeploy.supportedNetworks();
        assertEq(declaredSuite.dependencies.get().length, 2);
        assertEq(declaredSuite.dependencies.get()[0].networks, networks);
        assertEq(declaredSuite.dependencies.get()[0].dependency.deployedAddress, proxy.factory);
        assertEq(declaredSuite.dependencies.get()[1].networks, networks);
        assertEq(declaredSuite.dependencies.get()[1].dependency.deployedAddress, proxy.beacon);
        assertNotEq(declaredSuite.storedDeployedAddress, LibRainDeployClone.cloneDeployedAddress(params));
    }

    /// A per-network beacon proxy declaration carries each network's init data and address, in the
    /// given chain id order, and no stored address.
    function testPerNetworkBeaconProxySuiteDerivesEveryField() external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(true);
        uint256[] memory chainIds = perNetworkCloneChainIds();
        DeploySuite memory declaredSuite = declaredSuiteOf(proxy, chainIds);

        assertEq(
            LibRainDeployCloneMechanism.mechanismTag(declaredSuite.mechanismData.get()),
            BEACON_PROXY_PER_NETWORK_MECHANISM
        );
        assertEq(declaredSuite.storedDeployedAddress, address(0));
        assertEq(declaredSuite.creationCode.get(), LibRainDeployBeaconProxy.beaconProxyCreationCode(proxy.beacon));
        assertEq(declaredSuite.storedRuntimeCode.get(), proxy.runtimeCode);
        assertEq(declaredSuite.artifactPath, BEACON_PROXY_ARTIFACT_PATH);

        CloneNetworks memory clones = networksOf(declaredSuite);
        assertEq(declaredSuite.mechanismData.get(), abi.encode(BEACON_PROXY_PER_NETWORK_MECHANISM, abi.encode(clones)));
        assertEq(clones.factory, proxy.factory);
        assertEq(clones.implementation, proxy.beacon);
        assertEq(clones.salt, proxy.salt);
        assertEq(clones.networks.length, chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertEq(clones.networks[i].chainId, chainIds[i]);
            assertEq(clones.networks[i].data, perNetworkCloneInitData(chainIds[i]));
            CloneParams memory params = CloneParams({
                factory: proxy.factory, implementation: proxy.beacon, data: clones.networks[i].data, salt: proxy.salt
            });
            assertEq(clones.networks[i].deployedAddress, LibRainDeployBeaconProxy.beaconProxyDeployedAddress(params));
        }
        assertNotEq(clones.networks[0].deployedAddress, clones.networks[1].deployedAddress);
    }

    /// Each mechanism tag is per network or beacon proxy exactly as its name says, and the Zoltu tag is neither.
    function testIsPerNetworkAndIsBeaconProxyOfEveryMechanism() external view {
        DeploySuite memory suite;
        suite.mechanismData = LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData());
        assertFalse(LibRainDeployCloneMechanism.isPerNetwork(suite));
        assertFalse(LibRainDeployCloneMechanism.isBeaconProxy(suite));
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(CLONE_MECHANISM, bytes("")));
        assertFalse(LibRainDeployCloneMechanism.isPerNetwork(suite));
        assertFalse(LibRainDeployCloneMechanism.isBeaconProxy(suite));
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, bytes("")));
        assertTrue(LibRainDeployCloneMechanism.isPerNetwork(suite));
        assertFalse(LibRainDeployCloneMechanism.isBeaconProxy(suite));
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(BEACON_PROXY_MECHANISM, bytes("")));
        assertFalse(LibRainDeployCloneMechanism.isPerNetwork(suite));
        assertTrue(LibRainDeployCloneMechanism.isBeaconProxy(suite));
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(BEACON_PROXY_PER_NETWORK_MECHANISM, bytes("")));
        assertTrue(LibRainDeployCloneMechanism.isPerNetwork(suite));
        assertTrue(LibRainDeployCloneMechanism.isBeaconProxy(suite));
    }

    /// `paramsAddress` follows the suite's mechanism tag: the beacon proxy derivation for a beacon
    /// proxy, the clone derivation for a clone.
    function testParamsAddressFollowsTheMechanism(CloneParams memory params) external view {
        DeploySuite memory suite;
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(BEACON_PROXY_MECHANISM, bytes("")));
        assertEq(
            LibRainDeployCloneMechanism.paramsAddress(suite, params),
            LibRainDeployBeaconProxy.beaconProxyDeployedAddress(params)
        );
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(BEACON_PROXY_PER_NETWORK_MECHANISM, bytes("")));
        assertEq(
            LibRainDeployCloneMechanism.paramsAddress(suite, params),
            LibRainDeployBeaconProxy.beaconProxyDeployedAddress(params)
        );
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(CLONE_MECHANISM, bytes("")));
        assertEq(
            LibRainDeployCloneMechanism.paramsAddress(suite, params), LibRainDeployClone.cloneDeployedAddress(params)
        );
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, bytes("")));
        assertEq(
            LibRainDeployCloneMechanism.paramsAddress(suite, params), LibRainDeployClone.cloneDeployedAddress(params)
        );
    }

    /// A beacon proxy is placed locally at its derived address with its frozen runtime code, once for each of its
    /// networks, and its beacon is left as declared.
    function testBeaconProxySuiteDeploysLocallyToItsDerivedAddress() external {
        DeploySuite memory suite = suiteOf(declaredBeaconProxy(false), perNetworkCloneChainIds());
        address[] memory deployed = sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed, sDeploy.externalDeployedAddresses(LibEncodableDeploySuite.encodable(suite)));
        assertEq(deployed.length, suite.networks.length);
        for (uint256 i = 0; i < deployed.length; i++) {
            assertEq(deployed[i], suite.storedDeployedAddress);
        }
        assertEq(deployed[0].code, suite.storedRuntimeCode.get());
        address beacon = abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneParams)).implementation;
        assertEq(keccak256(beacon.code), suite.dependencies.get()[1].dependency.codeHash);
        assertEq(vm.load(deployed[0], ERC1967Utils.BEACON_SLOT), bytes32(uint256(uint160(beacon))), "beacon slot");
    }

    /// A per-network beacon proxy deploys locally to each network's address.
    function testPerNetworkBeaconProxySuiteDeploysLocallyToEachNetworksAddress() external {
        DeploySuite memory suite = suiteOf(declaredBeaconProxy(true), perNetworkCloneChainIds());
        address[] memory deployed = sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed, sDeploy.externalDeployedAddresses(LibEncodableDeploySuite.encodable(suite)));
        assertEq(deployed.length, 2);
        assertNotEq(deployed[0], deployed[1]);
        assertEq(deployed[0].code, suite.storedRuntimeCode.get());
        assertEq(deployed[1].code, suite.storedRuntimeCode.get());
    }

    /// A beacon proxy's local derivation never calls its factory, so neither a factory landing off the formula nor
    /// one reading storage is reached: the frozen runtime code is placed at the derived address.
    function testBeaconProxyLocalDerivationNeverCallsTheFactory() external {
        DeploySuite memory suite = suiteOf(declaredBeaconProxy(false), perNetworkCloneChainIds());
        address factory = suite.dependencies.get()[0].dependency.deployedAddress;
        suite.dependencies = LibLazyBytes.inlined(
            LibNetworkDependencies.replacing(
                suite.dependencies.get(),
                DeployDependency({
                    deployedAddress: factory,
                    codeHash: keccak256(type(MockStorageReadingBeaconProxyFactory).runtimeCode)
                })
            )
        );
        vm.etch(factory, type(MockStorageReadingBeaconProxyFactory).runtimeCode);
        vm.expectCall(factory, bytes(""), 0);
        address[] memory deployed = sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed[0], suite.storedDeployedAddress);
        assertEq(deployed[0].code, suite.storedRuntimeCode.get());
    }

    /// A beacon proxy suite, one-data or per-network, that does not declare its beacon on a network is refused
    /// naming the beacon by that network's on-chain checks.
    function testBeaconProxySuiteMissingItsBeaconIsRefused(bool initDataPerNetwork) external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(initDataPerNetwork);
        DeploySuite memory suite = suiteOf(proxy, perNetworkCloneChainIds());
        suite.dependencies =
            LibLazyBytes.inlined(LibNetworkDependencies.without(suite.dependencies.get(), proxy.beacon));
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(suite.networks);
        assertTrue(configs.length > 0);
        for (uint256 i = 0; i < configs.length; i++) {
            vm.expectRevert(abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, proxy.beacon));
            sDeploy.externalCheckOnChain(
                LibEncodableDeploySuite.encodable(suite),
                configs[i].name,
                configs[i].chainId,
                suite.storedDeployedAddress
            );
        }
    }

    /// A beacon proxy declaration with init data per network AND one init data for every network is
    /// refused naming its suite.
    function testBeaconProxySuiteRefusesDataBesidePerNetworkData(bytes memory data) external {
        vm.assume(data.length != 0);
        vm.expectRevert(abi.encodeWithSelector(CloneDataAmbiguous.selector, "beacon-proxy"));
        this.externalPerNetworkSuiteWithData(data);
    }

    /// A beacon proxy suite whose creation code is not the beacon proxy's over its beacon is
    /// refused, including the clone creation code over the same beacon.
    function testBeaconProxyCreationCodeThatIsNotTheProxyIsRefused() external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(false);
        DeploySuite memory suite = suiteOf(proxy, perNetworkCloneChainIds());

        suite.creationCode = LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(proxy.beacon));
        vm.expectRevert(abi.encodeWithSelector(CloneCreationCodeMismatch.selector, suite.suite));
        sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));

        suite.creationCode = LibLazyBytes.inlined(LibRainDeployBeaconProxy.beaconProxyCreationCode(proxy.factory));
        vm.expectRevert(abi.encodeWithSelector(CloneCreationCodeMismatch.selector, suite.suite));
        sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
    }

    /// A clone suite over a beacon proxy's params is refused as a creation code mismatch: the
    /// mechanism tag, not the params, says which proxy is deployed.
    function testCloneSuiteCarryingBeaconProxyCreationCodeIsRefused() external {
        DeploySuite memory suite = suiteOf(declaredBeaconProxy(false), perNetworkCloneChainIds());
        suite.mechanismData =
            LibLazyBytes.inlined(abi.encode(CLONE_MECHANISM, LibRainDeployCloneMechanism.payload(suite)));
        vm.expectRevert(abi.encodeWithSelector(CloneCreationCodeMismatch.selector, suite.suite));
        sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
    }

    /// A beacon proxy suite's deploy step is the beacon proxy step, deploying to its derived
    /// address with the beacon proxy's code.
    function testBeaconProxyDeployStepIsTheBeaconProxyStep() external {
        DeploySuite memory suite = suiteOf(declaredBeaconProxy(false), perNetworkCloneChainIds());
        address deployed = runDeployStep(suite);
        assertEq(deployed, suite.storedDeployedAddress);
        assertEq(deployed.codehash, suite.storedBytecodeHash);
    }

    /// A per-network beacon proxy suite's deploy step deploys that network's proxy.
    function testPerNetworkBeaconProxyDeployStepDeploysThatNetworksProxy() external {
        DeploySuite memory suite = suiteOf(declaredBeaconProxy(true), perNetworkCloneChainIds());
        address deployed = runDeployStep(suite);
        assertEq(deployed, sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 42161));
        assertEq(deployed.codehash, suite.storedBytecodeHash);
    }

    /// The address the beacon proxy derivation gives a per-network beacon proxy on one network.
    /// @param proxy The declaration.
    /// @param chainId The network's chain id.
    /// @return The address.
    function beaconProxyAddressOn(BeaconProxyDeploy memory proxy, uint256 chainId) internal pure returns (address) {
        return LibRainDeployBeaconProxy.beaconProxyDeployedAddress(
            CloneParams({
                factory: proxy.factory,
                implementation: proxy.beacon,
                data: perNetworkCloneInitData(chainId),
                salt: proxy.salt
            })
        );
    }

    /// A per-network beacon proxy suite recording only its first network.
    /// @param suite The suite.
    /// @return The suite with its other networks dropped.
    function firstNetworkOnly(DeploySuite memory suite) internal view returns (DeploySuite memory) {
        CloneNetworks memory clones = networksOf(suite);
        ChainDeploy[] memory first = new ChainDeploy[](1);
        first[0] = clones.networks[0];
        clones.networks = first;
        return LibRainDeployCloneMechanism.withPayload(suite, abi.encode(clones));
    }

    /// @param suiteEncoded The release.
    /// @param extended The networks declared for it.
    /// @return The release with them.
    function externalWithExtendedNetworks(EncodableDeploySuite memory suiteEncoded, ChainDeploy[] memory extended)
        external
        view
        returns (EncodableDeploySuite memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return LibEncodableDeploySuite.encodable(LibRainDeployCloneMechanism.appendExtendedNetworks(suite, extended));
    }

    /// A per-network beacon proxy records, and is addressed by, each network's own beacon proxy.
    function testPerNetworkBeaconProxyRecordsEachNetworksAddress() external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(true);
        uint256[] memory chainIds = perNetworkCloneChainIds();
        DeploySuite memory suite = suiteOf(proxy, chainIds);

        (bool[] memory isRecorded, address[] memory recorded) =
            sDeploy.externalRecordedAddresses(LibEncodableDeploySuite.encodable(suite));
        assertEq(isRecorded.length, 2);
        assertEq(recorded.length, 2);
        assertEq(LibRainDeployCloneMechanism.addressChainIds(suite), chainIds);
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertTrue(isRecorded[i]);
            assertEq(recorded[i], beaconProxyAddressOn(proxy, chainIds[i]));
            assertEq(
                sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(suite), chainIds[i]),
                beaconProxyAddressOn(proxy, chainIds[i])
            );
        }
    }

    /// A per-network beacon proxy takes an extended network held to that network's beacon proxy address.
    function testPerNetworkBeaconProxyTakesAnExtendedNetworkAtItsBeaconProxyAddress() external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(true);
        uint256[] memory chainIds = perNetworkCloneChainIds();
        DeploySuite memory release = firstNetworkOnly(suiteOf(proxy, chainIds));
        ChainDeploy[] memory extended = new ChainDeploy[](1);
        extended[0] = ChainDeploy({
            chainId: chainIds[1],
            data: perNetworkCloneInitData(chainIds[1]),
            deployedAddress: beaconProxyAddressOn(proxy, chainIds[1])
        });

        DeploySuite memory frozen =
            this.externalWithExtendedNetworks(LibEncodableDeploySuite.encodable(release), extended).lazy();
        (bool[] memory isRecorded, address[] memory recorded) =
            sDeploy.externalRecordedAddresses(LibEncodableDeploySuite.encodable(frozen));
        assertEq(recorded.length, 2);
        assertTrue(isRecorded[0]);
        assertTrue(isRecorded[1]);
        assertEq(
            sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(frozen), chainIds[1]),
            beaconProxyAddressOn(proxy, chainIds[1])
        );
    }

    /// Extended networks on a one-data beacon proxy suite are refused.
    function testExtendedNetworksOnAOneDataBeaconProxyAreRefused() external {
        DeploySuite memory oneData = suiteOf(declaredBeaconProxy(false), perNetworkCloneChainIds());
        ChainDeploy[] memory extended = new ChainDeploy[](1);
        extended[0] = ChainDeploy({chainId: 137, data: TEST_DATA, deployedAddress: oneData.storedDeployedAddress});
        vm.expectRevert(abi.encodeWithSelector(ExtendedNetworksUnexpected.selector, oneData.suite));
        this.externalWithExtendedNetworks(LibEncodableDeploySuite.encodable(oneData), extended);
    }

    /// A per-network beacon proxy is frozen only on the networks it records, and a broadcast to another is refused.
    function testPerNetworkBeaconProxyIsFrozenOnlyOnItsRecordedNetworks() external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(true);
        uint256[] memory chainIds = perNetworkCloneChainIds();
        DeploySuite memory declaredSuite = suiteOf(proxy, chainIds);
        DeploySuite memory release = firstNetworkOnly(declaredSuite);
        address polygonAddress = beaconProxyAddressOn(proxy, chainIds[1]);

        sDeploy.externalCheckNetworkFrozen(LibEncodableDeploySuite.encodable(release), "net", chainIds[0], address(1));
        vm.expectRevert(abi.encodeWithSelector(ExtendedNetworkUnfrozen.selector, release.suite, "net", address(2)));
        sDeploy.externalCheckNetworkFrozen(LibEncodableDeploySuite.encodable(release), "net", chainIds[1], address(2));

        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        vm.expectRevert(
            abi.encodeWithSelector(
                ExtendedNetworkUnfrozen.selector, release.suite, LibRainDeploy.POLYGON, polygonAddress
            )
        );
        sDeploy.externalCheckNetworksFrozen(
            LibEncodableDeploySuite.encodable(release), LibEncodableDeploySuite.encodable(declaredSuite), networks
        );
    }

    /// A per-network beacon proxy deployed locally on one chain deploys only that network's proxy, and keeps its
    /// mechanism data.
    function testPerNetworkBeaconProxyDeploysLocallyOnChainOnlyThatNetworksProxy() external {
        BeaconProxyDeploy memory proxy = declaredBeaconProxy(true);
        uint256[] memory chainIds = perNetworkCloneChainIds();
        DeploySuite memory suite = suiteOf(proxy, chainIds);
        bytes memory mechanismData = suite.mechanismData.get();

        vm.chainId(chainIds[1]);
        LibRainDeployCloneMechanism.deployLocallyOnChain(
            LibLocalDeployContexts.onCurrentChain(externalsOnly(), LibRainDeployDeclaration.emptyIndex(), vm), suite
        );
        assertEq(suite.mechanismData.get(), mechanismData);
        assertEq(beaconProxyAddressOn(proxy, chainIds[1]).code, suite.storedRuntimeCode.get());
        assertEq(beaconProxyAddressOn(proxy, chainIds[0]).code.length, 0);
    }
}
