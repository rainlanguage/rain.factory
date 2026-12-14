// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";

import {ERC1967Utils} from "@openzeppelin-contracts-5.7.0/proxy/ERC1967/ERC1967Utils.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {DeploySuite} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {LibDeploySuiteCopy} from "rain-deploy-0.1.60/src/lib/LibDeploySuiteCopy.sol";
import {DeployDependency, LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibNetworkDependencies} from "../../lib/LibNetworkDependencies.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.60/src/lib/LibRainDeployZoltuMechanism.sol";
import {ICloneableFactoryV7} from "../../../src/interface/ICloneableFactoryV7.sol";
import {ICLONEABLE_V2_SUCCESS} from "../../../src/interface/ICloneableV2.sol";
import {CloneParams, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {LibRainDeployBeaconProxy} from "../../../src/lib/LibRainDeployBeaconProxy.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    REGISTRY_BEACON_PROXY_ARTIFACT_PATH,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyDeploy,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    BEACON_PROXY_MECHANISM,
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    CLONE_MECHANISM,
    CLONE_PER_NETWORK_MECHANISM,
    CloneCreationCodeMismatch,
    ExtendedNetworksUnexpected,
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {ExampleCloneDeploy} from "../../concrete/ExampleCloneDeploy.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";
import {perNetworkCloneChainIds, perNetworkCloneNetworks} from "../../abstract/PerNetworkCloneDeploys.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title LibRainDeployCloneMechanismRegistryBeaconProxyTest
/// @notice The REGISTRY_BEACON_PROXY mechanism as `LibRainDeployCloneMechanism` reads it, through the example clone
/// declaration.
contract LibRainDeployCloneMechanismRegistryBeaconProxyTest is Test {
    bytes32 constant TEST_SALT = 0x1122334455667788990011223344556677889900112233445566778899001122;

    bytes constant TEST_DATA = hex"deadbeefcafe0102030405060708090a0b0c0d0e0f";

    string constant SUITE = "registry-beacon-proxy";

    ExampleCloneDeploy internal sDeploy;

    function setUp() external {
        sDeploy = new ExampleCloneDeploy();
    }

    /// `LibRegistryBeaconProxyTest.live`, its beacon also listed on each per-network clone chain, its factory and
    /// registry declared external deployments of `sDeploy`.
    function liveParams() internal returns (RegistryBeaconProxyParams memory) {
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, address(new MockCloneableV2()), address(this), TEST_DATA, TEST_SALT);
        params.beaconPerNetwork =
            LibRegistryBeaconProxyTest.alsoOn(vm, params, perNetworkCloneChainIds(), params.beaconPerNetwork[0].beacon);
        EncodableExternalDeployment[] memory declared =
            LibEncodableDeploySuite.encodable(LibRegistryBeaconProxyTest.externalDeploymentsOf(params));
        for (uint256 i = 0; i < declared.length; i++) {
            sDeploy.addExternalDeployment(declared[i]);
        }
        return params;
    }

    function suiteOf(RegistryBeaconProxyParams memory params) internal returns (DeploySuite memory) {
        RegistryBeaconProxyDeploy memory proxy =
            LibRegistryBeaconProxyTest.declared(SUITE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params));
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(proxy);
        suite.networks = perNetworkCloneNetworks();
        return suite;
    }

    function tagged(bytes memory mechanismData) internal pure returns (DeploySuite memory) {
        DeploySuite memory suite;
        suite.mechanismData = LibLazyBytes.inlined(mechanismData);
        return suite;
    }

    function externalWithExtendedNetworks(EncodableDeploySuite memory suiteEncoded, ChainDeploy[] memory extended)
        external
        view
        returns (EncodableDeploySuite memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return LibEncodableDeploySuite.encodable(LibRainDeployCloneMechanism.appendExtendedNetworks(suite, extended));
    }

    /// `proxy` with a coherent per-chain code record: at least one entry, distinct chain ids, each entry's non-empty
    /// proxy code under its hash, and the stored runtime code entry `pick`'s.
    function coherent(RegistryBeaconProxyDeploy memory proxy, uint256 pick) internal pure {
        if (proxy.beaconPerNetwork.length == 0) {
            proxy.beaconPerNetwork = new RegistryBeaconOnNetwork[](1);
        }
        for (uint256 i = 0; i < proxy.beaconPerNetwork.length; i++) {
            RegistryBeaconOnNetwork memory entry = proxy.beaconPerNetwork[i];
            entry.chainId = uint256(keccak256(abi.encode(i, entry.chainId)));
            if (entry.proxyRuntimeCode.length == 0) {
                entry.proxyRuntimeCode = abi.encodePacked(i);
            }
            entry.proxyCodeHash = keccak256(entry.proxyRuntimeCode);
        }
        proxy.runtimeCode = proxy.beaconPerNetwork[pick % proxy.beaconPerNetwork.length].proxyRuntimeCode;
    }

    function testRegistryBeaconProxySuiteDerivesEveryFieldFromTheDeclaration(
        RegistryBeaconProxyDeploy memory proxy,
        address beacon,
        uint256 pick
    ) external view {
        coherent(proxy, pick);
        RegistryBeaconProxyParams memory params = RegistryBeaconProxyParams({
            factory: proxy.factory,
            registry: proxy.registry,
            authority: proxy.authority,
            beaconName: proxy.beaconName,
            beaconPerNetwork: proxy.beaconPerNetwork,
            data: proxy.data,
            salt: proxy.salt
        });
        DeploySuite memory declaredSuite = LibRainDeployCloneMechanism.registryBeaconProxySuite(proxy);
        DeploySuite memory snapshot = declaredSuite;

        assertEq(snapshot.suite, proxy.suite);
        assertEq(snapshot.creationCode.get(), LibRainDeployRegistryBeaconProxy.registryBeaconProxyCreationCode(params));
        assertEq(
            snapshot.storedDeployedAddress, LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params)
        );
        assertEq(snapshot.storedRuntimeCode.get(), proxy.runtimeCode);
        assertEq(snapshot.storedBytecodeHash, keccak256(proxy.runtimeCode));
        assertEq(snapshot.artifactPath, REGISTRY_BEACON_PROXY_ARTIFACT_PATH);
        assertEq(abi.encode(snapshot.dependencies.get()), abi.encode(proxy.dependencies));
        assertEq(snapshot.mechanismData.get(), abi.encode(REGISTRY_BEACON_PROXY_MECHANISM, abi.encode(params)));
        assertEq(
            LibRainDeployCloneMechanism.mechanismTag(snapshot.mechanismData.get()), REGISTRY_BEACON_PROXY_MECHANISM
        );
        assertEq(snapshot.networks.length, 0);
        assertNotEq(
            snapshot.storedDeployedAddress,
            LibRainDeployBeaconProxy.beaconProxyDeployedAddress(
                CloneParams({factory: proxy.factory, implementation: beacon, data: proxy.data, salt: proxy.salt})
            )
        );
    }

    function testIsRegistryBeaconProxyOnlyForItsTag() external view {
        DeploySuite memory registry = tagged(abi.encode(REGISTRY_BEACON_PROXY_MECHANISM, bytes("")));
        assertTrue(LibRainDeployCloneMechanism.isRegistryBeaconProxy(registry));
        assertFalse(LibRainDeployCloneMechanism.isPerNetwork(registry));
        assertFalse(LibRainDeployCloneMechanism.isBeaconProxy(registry));

        bytes32[4] memory others =
            [CLONE_MECHANISM, CLONE_PER_NETWORK_MECHANISM, BEACON_PROXY_MECHANISM, BEACON_PROXY_PER_NETWORK_MECHANISM];
        for (uint256 i = 0; i < others.length; i++) {
            assertFalse(LibRainDeployCloneMechanism.isRegistryBeaconProxy(tagged(abi.encode(others[i], bytes("")))));
        }
        assertFalse(
            LibRainDeployCloneMechanism.isRegistryBeaconProxy(tagged(LibRainDeployZoltuMechanism.mechanismData()))
        );
        assertFalse(LibRainDeployCloneMechanism.isRegistryBeaconProxy(tagged("")));
        assertFalse(
            LibRainDeployCloneMechanism.isRegistryBeaconProxy(
                //forge-lint: disable-next-line(unsafe-typecast)
                tagged(abi.encodePacked(bytes31(REGISTRY_BEACON_PROXY_MECHANISM)))
            )
        );
    }

    function testIsRegistryBeaconProxyIsFalseForAnyOtherTag(bytes32 tag, bytes memory data) external view {
        vm.assume(tag != REGISTRY_BEACON_PROXY_MECHANISM);
        assertFalse(LibRainDeployCloneMechanism.isRegistryBeaconProxy(tagged(abi.encode(tag, data))));
    }

    function testRegistryBeaconProxySuiteResolvesToItsMechanism() external {
        assertEq(
            sDeploy.externalMechanismOf(LibEncodableDeploySuite.encodable(suiteOf(liveParams()))),
            REGISTRY_BEACON_PROXY_MECHANISM
        );
    }

    function onlyEntry(RegistryBeaconProxyParams memory params, uint256 i)
        internal
        pure
        returns (RegistryBeaconProxyParams memory)
    {
        RegistryBeaconProxyParams memory narrowed = abi.decode(abi.encode(params), (RegistryBeaconProxyParams));
        narrowed.beaconPerNetwork = new RegistryBeaconOnNetwork[](1);
        narrowed.beaconPerNetwork[0] = params.beaconPerNetwork[i];
        return narrowed;
    }

    function containsWord(bytes memory data, bytes32 word) internal pure returns (bool) {
        for (uint256 i = 0; i + 32 <= data.length; i++) {
            bytes32 at;
            assembly ("memory-safe") {
                at := mload(add(add(data, 0x20), i))
            }
            if (at == word) {
                return true;
            }
        }
        return false;
    }

    function testRegistryBeaconProxyAddressIsTheSameOnEveryNetworkAndStepDataIsEachNetworksOwnEntry(uint256 chainId)
        external
    {
        RegistryBeaconProxyParams memory params = liveParams();
        DeploySuite memory suite = suiteOf(params);
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);

        uint256[] memory chainIds = new uint256[](3);
        chainIds[0] = 42161;
        chainIds[1] = 137;
        chainIds[2] = chainId;
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertEq(sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), chainIds[i]), expected);
            assertEq(sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(suite), chainIds[i]), expected);
        }
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            assertEq(
                sDeploy.externalDeployStepData(
                    LibEncodableDeploySuite.encodable(suite), params.beaconPerNetwork[i].chainId
                ),
                abi.encode(onlyEntry(params, i))
            );
        }

        address[] memory deployed = sDeploy.externalDeployedAddresses(LibEncodableDeploySuite.encodable(suite));
        (bool[] memory isRecorded, address[] memory recorded) =
            sDeploy.externalRecordedAddresses(LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed.length, 2);
        assertEq(recorded.length, 2);
        for (uint256 i = 0; i < deployed.length; i++) {
            assertEq(deployed[i], expected);
            assertTrue(isRecorded[i]);
            assertEq(recorded[i], expected);
        }
        assertEq(LibRainDeployCloneMechanism.addressChainIds(suite).length, 0);
    }

    function testRegistryBeaconProxyStepDataOnEachNetworkHoldsOnlyThatNetworksBeacon() external {
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, address(new MockCloneableV2()), address(this), TEST_DATA, TEST_SALT);
        address arbitrumBeacon = params.beaconPerNetwork[0].beacon;
        address polygonBeacon = address(new UpgradeableBeacon(address(new MockCloneableV2()), address(this)));
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](2);
        params.beaconPerNetwork[0] = LibRegistryBeaconProxyTest.onNetwork(vm, params, 42161, arbitrumBeacon);
        params.beaconPerNetwork[1] = LibRegistryBeaconProxyTest.onNetwork(vm, params, 137, polygonBeacon);
        EncodableExternalDeployment[] memory declared =
            LibEncodableDeploySuite.encodable(LibRegistryBeaconProxyTest.externalDeploymentsOf(params));
        for (uint256 i = 0; i < declared.length; i++) {
            sDeploy.addExternalDeployment(declared[i]);
        }
        DeploySuite memory suite = suiteOf(params);

        for (uint256 i = 0; i < 2; i++) {
            bytes memory data = sDeploy.externalDeployStepData(
                LibEncodableDeploySuite.encodable(suite), params.beaconPerNetwork[i].chainId
            );
            RegistryBeaconProxyParams memory decoded = abi.decode(data, (RegistryBeaconProxyParams));
            assertEq(decoded.beaconPerNetwork.length, 1);
            assertEq(abi.encode(decoded), abi.encode(onlyEntry(params, i)));
            address other = params.beaconPerNetwork[1 - i].beacon;
            assertFalse(containsWord(data, bytes32(uint256(uint160(other)))));
            assertTrue(containsWord(data, bytes32(uint256(uint160(params.beaconPerNetwork[i].beacon)))));
        }
    }

    function testRegistryBeaconProxyDeployedAddressIsDerivedFromItsFactoryCallNotItsStoredAddress(address stored)
        external
    {
        DeploySuite memory suite = suiteOf(liveParams());
        address expected = suite.storedDeployedAddress;
        vm.assume(stored != expected);
        suite.storedDeployedAddress = stored;
        assertEq(sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 42161), expected);
        assertEq(sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(suite), 42161), stored);
    }

    function testRegistryBeaconProxySuiteDeploysLocallyToItsAddressOnEveryNetwork() external {
        DeploySuite memory suite = suiteOf(liveParams());
        address[] memory deployed = sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed, sDeploy.externalDeployedAddresses(LibEncodableDeploySuite.encodable(suite)));
        assertEq(deployed.length, 2);
        for (uint256 i = 0; i < deployed.length; i++) {
            assertEq(deployed[i], suite.storedDeployedAddress);
        }
        assertEq(suite.storedDeployedAddress.code, suite.storedRuntimeCode.get());
    }

    /// The local step initializes the proxy, so the recorded code answers `initialize` with success before `tail`.
    function testRegistryBeaconProxyLocalDeployEtchesItsStoredRuntimeCodeWithoutCallingFactoryOrRegistry(bytes memory tail)
        external
    {
        bytes memory runtimeCode = bytes.concat(hex"7f", ICLONEABLE_V2_SUCCESS, hex"60005260206000f3", tail);
        RegistryBeaconProxyParams memory params = liveParams();
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            params.beaconPerNetwork[i].proxyRuntimeCode = runtimeCode;
            params.beaconPerNetwork[i].proxyCodeHash = keccak256(runtimeCode);
        }
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(SUITE, params, runtimeCode)
        );
        suite.networks = perNetworkCloneNetworks();
        suite.dependencies = LibLazyBytes.inlined(
            LibNetworkDependencies.replacing(
                suite.dependencies.get(),
                DeployDependency({deployedAddress: params.factory, codeHash: keccak256(hex"fe")})
            )
        );
        suite.dependencies = LibLazyBytes.inlined(
            LibNetworkDependencies.replacing(
                suite.dependencies.get(),
                DeployDependency({deployedAddress: params.registry, codeHash: keccak256(hex"fe")})
            )
        );

        vm.etch(params.factory, hex"fe");
        vm.etch(params.registry, hex"fe");
        vm.expectCall(params.factory, bytes(""), 0);
        vm.expectCall(params.registry, bytes(""), 0);
        address[] memory deployed = sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed[0], suite.storedDeployedAddress);
        assertEq(suite.storedDeployedAddress.code, runtimeCode);
    }

    function testRegistryBeaconProxyLocalDeployOnChainEtchesItsStoredRuntimeCodeWithoutCallingFactoryOrRegistry()
        external
    {
        RegistryBeaconProxyParams memory params = liveParams();
        DeploySuite memory suite = suiteOf(params);
        suite.dependencies = LibLazyBytes.inlined(
            LibNetworkDependencies.replacing(
                suite.dependencies.get(),
                DeployDependency({deployedAddress: params.factory, codeHash: keccak256(hex"fe")})
            )
        );
        suite.dependencies = LibLazyBytes.inlined(
            LibNetworkDependencies.replacing(
                suite.dependencies.get(),
                DeployDependency({deployedAddress: params.registry, codeHash: keccak256(hex"fe")})
            )
        );

        vm.chainId(137);
        vm.etch(params.factory, hex"fe");
        vm.etch(params.registry, hex"fe");
        vm.expectCall(params.factory, bytes(""), 0);
        vm.expectCall(params.registry, bytes(""), 0);
        sDeploy.externalDeployLocallyOnChain(vm, LibRainDeploy.POLYGON, LibEncodableDeploySuite.encodable(suite));
        assertEq(suite.storedDeployedAddress.code, suite.storedRuntimeCode.get());
        assertEq(
            vm.load(suite.storedDeployedAddress, ERC1967Utils.BEACON_SLOT),
            bytes32(uint256(uint160(LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, 137).beacon))),
            "beacon slot"
        );
    }

    function expectCreationCodeRefused(DeploySuite memory suite, bytes memory creationCode) internal {
        suite.creationCode = LibLazyBytes.inlined(creationCode);
        vm.expectRevert(abi.encodeWithSelector(CloneCreationCodeMismatch.selector, SUITE));
        sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
        vm.expectRevert(abi.encodeWithSelector(CloneCreationCodeMismatch.selector, SUITE));
        sDeploy.externalDeployLocallyOnChain(vm, LibRainDeploy.POLYGON, LibEncodableDeploySuite.encodable(suite));
    }

    function testRegistryBeaconProxyCreationCodeOverAnotherBindingIsRefused(address otherAddress, bytes32 otherName)
        external
    {
        RegistryBeaconProxyParams memory params = liveParams();
        DeploySuite memory suite = suiteOf(params);
        vm.assume(otherAddress != params.registry && otherAddress != params.authority);
        vm.assume(otherName != params.beaconName);

        RegistryBeaconProxyParams memory other = abi.decode(abi.encode(params), (RegistryBeaconProxyParams));
        other.registry = otherAddress;
        expectCreationCodeRefused(suite, LibRainDeployRegistryBeaconProxy.registryBeaconProxyCreationCode(other));

        other = abi.decode(abi.encode(params), (RegistryBeaconProxyParams));
        other.authority = otherAddress;
        expectCreationCodeRefused(suite, LibRainDeployRegistryBeaconProxy.registryBeaconProxyCreationCode(other));

        other = abi.decode(abi.encode(params), (RegistryBeaconProxyParams));
        other.beaconName = otherName;
        expectCreationCodeRefused(suite, LibRainDeployRegistryBeaconProxy.registryBeaconProxyCreationCode(other));
    }

    function testRegistryBeaconProxyCreationCodeOfAnotherMechanismIsRefused() external {
        RegistryBeaconProxyParams memory params = liveParams();
        DeploySuite memory suite = suiteOf(params);
        address beacon = params.beaconPerNetwork[0].beacon;
        expectCreationCodeRefused(suite, LibRainDeployBeaconProxy.beaconProxyCreationCode(beacon));
        expectCreationCodeRefused(suite, LibRainDeployClone.cloneCreationCode(beacon));
        expectCreationCodeRefused(suite, "");
    }

    function testRegistryBeaconProxyDeployStepIsTheRegistryBeaconProxyStep() external {
        RegistryBeaconProxyParams memory params = liveParams();
        DeploySuite memory suite = suiteOf(params);
        Vm stepVm = Vm(address(new LocalForkVm()));
        bytes memory data = sDeploy.externalDeployStepData(LibEncodableDeploySuite.encodable(suite), 42161);
        vm.chainId(42161);

        vm.expectCall(
            params.factory,
            abi.encodeCall(
                ICloneableFactoryV7.registryBeaconProxy,
                (params.registry, params.authority, params.beaconName, params.data, params.salt)
            ),
            1
        );
        address deployed = sDeploy.externalRunDeployStep(
            stepVm, LibEncodableDeploySuite.encodable(suite), LibRainDeploy.ARBITRUM_ONE, address(this), data
        );
        assertEq(deployed, suite.storedDeployedAddress);
        assertEq(deployed.codehash, suite.storedBytecodeHash);
    }

    function testRegistryBeaconProxyDeployStepRefusesABindingToAnotherBeacon() external {
        RegistryBeaconProxyParams memory params = liveParams();
        DeploySuite memory suite = suiteOf(params);
        address otherBeacon = address(new UpgradeableBeacon(address(new MockCloneableV2()), address(this)));
        vm.warp(block.timestamp + 1);
        LibRegistryBeaconProxyTest.bind(vm, params.registry, otherBeacon);
        Vm stepVm = Vm(address(new LocalForkVm()));
        bytes memory data = sDeploy.externalDeployStepData(LibEncodableDeploySuite.encodable(suite), 42161);
        vm.chainId(42161);

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                params.beaconPerNetwork[0].beacon,
                otherBeacon
            )
        );
        sDeploy.externalRunDeployStep(
            stepVm, LibEncodableDeploySuite.encodable(suite), LibRainDeploy.ARBITRUM_ONE, address(this), data
        );
    }

    function testExtendedNetworksOnARegistryBeaconProxyAreRefused() external {
        DeploySuite memory suite = suiteOf(liveParams());
        assertEq(
            this.externalWithExtendedNetworks(LibEncodableDeploySuite.encodable(suite), new ChainDeploy[](0))
            .mechanismData,
            suite.mechanismData.get()
        );

        ChainDeploy[] memory extended = new ChainDeploy[](1);
        extended[0] = ChainDeploy({chainId: 137, data: TEST_DATA, deployedAddress: suite.storedDeployedAddress});
        vm.expectRevert(abi.encodeWithSelector(ExtendedNetworksUnexpected.selector, SUITE));
        this.externalWithExtendedNetworks(LibEncodableDeploySuite.encodable(suite), extended);
    }

    function testRegistryBeaconProxySuiteMissingADependencyIsRefused() external {
        RegistryBeaconProxyParams memory params = liveParams();
        DeploySuite memory declared = suiteOf(params);
        address[2] memory required = [params.factory, params.registry];

        for (uint256 missing = 0; missing < required.length; missing++) {
            DeploySuite memory suite = LibDeploySuiteCopy.copy(declared);
            suite.dependencies =
                LibLazyBytes.inlined(LibNetworkDependencies.without(declared.dependencies.get(), required[missing]));
            assertEq(suite.dependencies.get().length, declared.dependencies.get().length - 1);

            bytes memory refusal =
                abi.encodeWithSelector(LibRainDeployClone.CloneDependencyUndeclared.selector, required[missing]);
            SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(suite.networks);
            for (uint256 i = 0; i < configs.length; i++) {
                vm.expectRevert(refusal);
                sDeploy.externalCheckOnChain(
                    LibEncodableDeploySuite.encodable(suite),
                    configs[i].name,
                    configs[i].chainId,
                    suite.storedDeployedAddress
                );
            }
        }
    }
}
