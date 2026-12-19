// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {ERC1967Utils} from "@openzeppelin-contracts-5.7.0/proxy/ERC1967/ERC1967Utils.sol";
import {ICloneableFactoryV7} from "../../../src/interface/ICloneableFactoryV7.sol";
import {REGISTRY_BEACON_PROXY_CREATION_CODE} from "../../../src/generated/RegistryBeaconProxy.sol";
import {DelegatedBeacon, ZeroBeaconCodeSize} from "../../../src/lib/LibICloneableFactoryV5.sol";
import {BeaconBindingTypeMismatch} from "../../../src/lib/LibICloneableFactoryV7.sol";
import {TestCloneFactory} from "../../../src/test/TestCloneFactory.sol";
import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.62/src/interface/IConfigRegistryV5.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    REGISTRY_BEACON_PROXY_ARTIFACT_PATH,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {RegistryBeaconProxy} from "../../../script/RegistryBeaconProxy.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";
import {MockDirtyOwnerCloneable} from "../../concrete/MockDirtyOwnerCloneable.sol";
import {MockLongOwnerCloneable} from "../../concrete/MockLongOwnerCloneable.sol";
import {MockMisansweringOwnerCloneable} from "../../concrete/MockMisansweringOwnerCloneable.sol";
import {MockOriginOwnedCloneable} from "../../concrete/MockOriginOwnedCloneable.sol";
import {MockOwnable2StepBeacon} from "../../concrete/MockOwnable2StepBeacon.sol";

/// @title LibRainDeployRegistryBeaconProxyTest
/// @notice `LibRainDeployRegistryBeaconProxy`'s derivations, generator and deploy step, against a real
/// `TestCloneFactory`, `ConfigRegistry` and `UpgradeableBeacon`.
contract LibRainDeployRegistryBeaconProxyTest is Test {
    bytes32 constant TEST_SALT = 0x1122334455667788990011223344556677889900112233445566778899001122;

    bytes constant TEST_DATA = hex"deadbeefcafe0102030405060708090a0b0c0d0e0f";

    address constant DEPLOYER = address(0xD3910E8);

    address constant UNLIVED_BEACON = address(0xBEAC0);

    function externalDeployStep(string memory network, address deployer, bytes memory paramsData)
        external
        returns (address)
    {
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep(vm, network, deployer, paramsData);
    }

    function externalRuntimeCode(
        RegistryBeaconProxyParams memory params,
        address beacon,
        address implementation,
        bytes memory implementationCode
    ) external returns (bytes memory) {
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
            vm, params, beacon, implementation, implementationCode
        );
    }

    function externalRuntimeCodeOnNetwork(RegistryBeaconProxyParams memory params, uint256 chainId)
        external
        returns (bytes memory)
    {
        return LibRegistryBeaconProxyTest.runtimeOnChain(vm, params, mockDependencies(params), chainId);
    }

    /// Each implementation `params`'s beacons serve, declared with `MockCloneableV2`'s runtime code.
    function mockDependencies(RegistryBeaconProxyParams memory params)
        internal
        pure
        returns (DeployDependency[] memory)
    {
        DeployDependency[] memory dependencies = new DeployDependency[](params.beaconPerNetwork.length);
        for (uint256 i = 0; i < dependencies.length; i++) {
            dependencies[i] = DeployDependency({
                deployedAddress: params.beaconPerNetwork[i].implementation,
                codeHash: keccak256(type(MockCloneableV2).runtimeCode)
            });
        }
        return dependencies;
    }

    function externalCheckBeacon(string memory network, RegistryBeaconProxyParams memory params) external view {
        LibRainDeployRegistryBeaconProxy.checkBeacon(network, block.chainid, params);
    }

    function externalBeaconOnNetwork(RegistryBeaconProxyParams memory params, uint256 chainId)
        external
        pure
        returns (RegistryBeaconOnNetwork memory)
    {
        return LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, chainId);
    }

    function externalNarrowedToNetwork(RegistryBeaconProxyParams memory params, uint256 chainId)
        external
        pure
        returns (RegistryBeaconProxyParams memory)
    {
        return LibRainDeployRegistryBeaconProxy.narrowedToNetwork(params, chainId);
    }

    function liveParams(address implementation, bytes memory data) internal returns (RegistryBeaconProxyParams memory) {
        return LibRegistryBeaconProxyTest.live(vm, implementation, address(this), data, TEST_SALT);
    }

    function unlivedParams() internal pure returns (RegistryBeaconProxyParams memory) {
        return RegistryBeaconProxyParams({
            factory: address(0xFAC7),
            registry: address(0x12E6),
            authority: LibRegistryBeaconProxyTest.AUTHORITY,
            beaconName: LibRegistryBeaconProxyTest.BEACON_NAME,
            beaconPerNetwork: new RegistryBeaconOnNetwork[](0),
            data: TEST_DATA,
            salt: TEST_SALT
        });
    }

    /// Three chains, each on its own beacon at its own address and code hash, serving a `MockCloneableV2` at its own
    /// address.
    function threeChains() internal pure returns (RegistryBeaconOnNetwork[] memory) {
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = new RegistryBeaconOnNetwork[](3);
        beaconPerNetwork[0] = RegistryBeaconOnNetwork({
            chainId: 42161,
            beacon: address(0xBEAC1),
            codeHash: keccak256("arbitrum"),
            proxyCodeHash: bytes32(0),
            proxyRuntimeCode: "",
            implementation: address(0x1A91)
        });
        beaconPerNetwork[1] = RegistryBeaconOnNetwork({
            chainId: 8453,
            beacon: address(0xBEAC2),
            codeHash: keccak256("base"),
            proxyCodeHash: bytes32(0),
            proxyRuntimeCode: "",
            implementation: address(0x1A92)
        });
        beaconPerNetwork[2] = RegistryBeaconOnNetwork({
            chainId: 137,
            beacon: address(0xBEAC3),
            codeHash: keccak256("polygon"),
            proxyCodeHash: bytes32(0),
            proxyRuntimeCode: "",
            implementation: address(0x1A93)
        });
        return beaconPerNetwork;
    }

    /// `unlivedParams` over `threeChains`, each entry carrying the proxy code its beacon gives.
    function unlivedThreeChains() internal returns (RegistryBeaconProxyParams memory) {
        RegistryBeaconProxyParams memory params = unlivedParams();
        params.beaconPerNetwork = threeChains();
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            params.beaconPerNetwork[i] = LibRegistryBeaconProxyTest.withProxyCode(
                vm, params, params.beaconPerNetwork[i], type(MockCloneableV2).runtimeCode
            );
        }
        return params;
    }

    function copy(RegistryBeaconProxyParams memory params) internal pure returns (RegistryBeaconProxyParams memory) {
        return RegistryBeaconProxyParams({
            factory: params.factory,
            registry: params.registry,
            authority: params.authority,
            beaconName: params.beaconName,
            beaconPerNetwork: params.beaconPerNetwork,
            data: params.data,
            salt: params.salt
        });
    }

    function expectSeatsDeployKey(RegistryBeaconProxyParams memory params) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxySeatsDeployKey.selector,
                LibRainDeploy.ARBITRUM_ONE,
                LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params)
            )
        );
    }

    function testRegistryBeaconProxyCreationCode(RegistryBeaconProxyParams memory params) external pure {
        bytes memory arguments = abi.encode(params.registry, params.authority, params.beaconName);
        assertEq(
            LibRainDeployRegistryBeaconProxy.registryBeaconProxyCreationCode(params),
            bytes.concat(REGISTRY_BEACON_PROXY_CREATION_CODE, arguments)
        );
    }

    function testRegistryBeaconProxyAddressIsTheV7Formula(RegistryBeaconProxyParams memory params) external pure {
        bytes32 salt =
            keccak256(abi.encode(keccak256("rain.factory.registrybeaconproxy"), params.salt, keccak256(params.data)));
        bytes32 initCodeHash = keccak256(
            bytes.concat(
                type(RegistryBeaconProxy).creationCode, abi.encode(params.registry, params.authority, params.beaconName)
            )
        );
        address expected =
            address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), params.factory, salt, initCodeHash)))));
        assertEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params), expected);
    }

    function testRegistryBeaconProxyAddressMatchesARealFactory(bytes32 salt, bytes memory data) external {
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, address(new MockCloneableV2()), address(this), data, salt);
        ICloneableFactoryV7 factory = ICloneableFactoryV7(params.factory);
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        assertEq(
            factory.predictRegistryBeaconProxyAddress(params.registry, params.authority, params.beaconName, data, salt),
            expected
        );
        assertEq(
            factory.registryBeaconProxy(params.registry, params.authority, params.beaconName, data, salt), expected
        );
    }

    function testRegistryBeaconProxyAddressMovesWithEveryCommittedInput(
        RegistryBeaconProxyParams memory params,
        uint160 delta,
        bytes32 other
    ) external pure {
        vm.assume(delta != 0 && other != params.salt && other != params.beaconName);
        address base = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        RegistryBeaconProxyParams memory moved = copy(params);
        unchecked {
            moved.factory = address(uint160(params.factory) + delta);
        }
        assertNotEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "factory");
        moved = copy(params);
        unchecked {
            moved.registry = address(uint160(params.registry) + delta);
        }
        assertNotEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "registry");
        moved = copy(params);
        unchecked {
            moved.authority = address(uint160(params.authority) + delta);
        }
        assertNotEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "authority");
        moved = copy(params);
        moved.beaconName = other;
        assertNotEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "beacon name");
        moved = copy(params);
        moved.salt = other;
        assertNotEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "salt");
        moved = copy(params);
        moved.data = abi.encodePacked(params.data, hex"00");
        assertNotEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "data");
    }

    function testRegistryBeaconProxyAddressIsTheSameWhateverTheBeaconPerNetwork(
        RegistryBeaconProxyParams memory params,
        RegistryBeaconOnNetwork[] memory other
    ) external pure {
        address base = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        RegistryBeaconProxyParams memory moved = copy(params);
        moved.beaconPerNetwork = other;
        assertEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "other list");
        moved.beaconPerNetwork = threeChains();
        assertEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "three chains");
        moved.beaconPerNetwork = new RegistryBeaconOnNetwork[](0);
        assertEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(moved), base, "empty list");
    }

    function testRegistryBeaconProxyArtifactPathResolvesToNothing() external view {
        string[] memory parts = vm.split(REGISTRY_BEACON_PROXY_ARTIFACT_PATH, ".sol:");
        assertEq(parts.length, 2, "one .sol: separator");
        assertEq(parts[1], "RegistryBeaconProxy", "contract name");
        try vm.getCode(REGISTRY_BEACON_PROXY_ARTIFACT_PATH) returns (bytes memory) {
            revert("artifact path resolved");
        } catch {}
    }

    function testRegistryBeaconProxyRuntimeCodeIsWhatARealFactoryDeploys(
        address registryAt,
        address beaconAt,
        bytes32 salt,
        bytes memory data
    ) external {
        assumeNotForgeAddress(registryAt);
        assumeNotForgeAddress(beaconAt);
        vm.assume(uint160(registryAt) > 0xffff && uint160(beaconAt) > 0xffff && registryAt != beaconAt);
        vm.assume(registryAt.code.length == 0 && beaconAt.code.length == 0);
        MockCloneableV2 implementation = new MockCloneableV2();
        TestCloneFactory factory = new TestCloneFactory();
        vm.assume(registryAt != address(implementation) && beaconAt != address(implementation));
        vm.assume(registryAt != address(factory) && beaconAt != address(factory));
        RegistryBeaconProxyParams memory params = RegistryBeaconProxyParams({
            factory: address(factory),
            registry: registryAt,
            authority: LibRegistryBeaconProxyTest.AUTHORITY,
            beaconName: LibRegistryBeaconProxyTest.BEACON_NAME,
            beaconPerNetwork: new RegistryBeaconOnNetwork[](0),
            data: data,
            salt: salt
        });
        params.beaconPerNetwork =
            LibRegistryBeaconProxyTest.onlyOn(vm, params, block.chainid, beaconAt, address(implementation));

        bytes memory generated = LibRegistryBeaconProxyTest.runtimeOnChain(
            vm, params, LibRegistryBeaconProxyTest.dependenciesOf(params), block.chainid
        );
        assertEq(registryAt.code.length, 0, "registry left behind");
        assertEq(beaconAt.code.length, 0, "beacon left behind");

        deployCodeTo("ConfigRegistry.sol:ConfigRegistry", registryAt);
        deployCodeTo(
            "UpgradeableBeacon.sol:UpgradeableBeacon", abi.encode(address(implementation), address(this)), beaconAt
        );
        LibRegistryBeaconProxyTest.bind(vm, registryAt, beaconAt);
        address proxy = factory.registryBeaconProxy(
            registryAt, LibRegistryBeaconProxyTest.AUTHORITY, LibRegistryBeaconProxyTest.BEACON_NAME, data, salt
        );
        assertEq(proxy, LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params));
        assertEq(proxy.code, generated);
        assertEq(MockCloneableV2(proxy).version(), 2);
    }

    function testRegistryBeaconProxyRuntimeCodeCommitsToTheBeacon(uint160 delta) external {
        vm.assume(delta != 0);
        RegistryBeaconProxyParams memory params = unlivedParams();
        MockCloneableV2 implementation = new MockCloneableV2();
        bytes memory base = LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
            vm, params, UNLIVED_BEACON, address(implementation), address(implementation).code
        );
        address moved;
        unchecked {
            moved = address(uint160(UNLIVED_BEACON) + delta);
        }
        vm.assume(
            uint160(moved) > 0xffff && moved != params.registry && moved != address(implementation)
                && moved.code.length == 0
        );
        assumeNotForgeAddress(moved);
        assertNotEq(
            LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
                vm, params, moved, address(implementation), address(implementation).code
            ),
            base
        );
    }

    function testRegistryBeaconProxyRuntimeCodeOnNetworkSimulatesEachChainsOwnBeacon() external {
        RegistryBeaconProxyParams memory params = unlivedParams();
        params.beaconPerNetwork = threeChains();
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            vm.etch(params.beaconPerNetwork[i].implementation, type(MockCloneableV2).runtimeCode);
        }
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            RegistryBeaconOnNetwork memory entry = params.beaconPerNetwork[i];
            assertEq(
                this.externalRuntimeCodeOnNetwork(params, entry.chainId),
                this.externalRuntimeCode(params, entry.beacon, entry.implementation, type(MockCloneableV2).runtimeCode)
            );
        }
        assertNotEq(this.externalRuntimeCodeOnNetwork(params, 42161), this.externalRuntimeCodeOnNetwork(params, 8453));
    }

    function testRegistryBeaconProxyRuntimeCodeOnNetworkRefusesAChainNotListed(uint256 chainId) external {
        RegistryBeaconProxyParams memory params = unlivedParams();
        params.beaconPerNetwork = threeChains();
        vm.assume(chainId != 42161 && chainId != 8453 && chainId != 137);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalRuntimeCodeOnNetwork(params, chainId);
    }

    function testRegistryBeaconProxyRuntimeCodeRefusesAnImplementationWithoutCode() external {
        RegistryBeaconProxyParams memory params = unlivedParams();
        address implementation = address(0x1A9E);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconConstructionFailed.selector,
                UNLIVED_BEACON,
                implementation
            )
        );
        this.externalRuntimeCode(params, UNLIVED_BEACON, implementation, "");
    }

    function testRegistryBeaconProxyRuntimeCodeOutlastsABindingAfterTheClock(uint32 ahead) external {
        vm.assume(ahead != 0);
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        bytes memory expected = LibRegistryBeaconProxyTest.runtimeOf(vm, params);
        uint256 moment = block.timestamp;
        vm.warp(moment + ahead);
        LibRegistryBeaconProxyTest.bind(vm, params.registry, params.beaconPerNetwork[0].beacon);
        vm.warp(moment);
        assertEq(LibRegistryBeaconProxyTest.runtimeOf(vm, params), expected);
        assertEq(block.timestamp, moment, "clock left moved");
    }

    function testRegistryBeaconProxyRuntimeCodeEtchesTheImplementationCodeItIsGiven() external {
        RegistryBeaconProxyParams memory params = unlivedParams();
        MockCloneableV2 deployed = new MockCloneableV2();
        bytes memory expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
            vm, params, UNLIVED_BEACON, address(deployed), address(deployed).code
        );
        address implementation = address(0x1A9E);
        assertEq(
            LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
                vm, params, UNLIVED_BEACON, implementation, address(deployed).code
            ),
            expected
        );
        assertEq(implementation.code.length, 0, "implementation left behind");
    }

    function testRegistryBeaconProxyRuntimeCodeRefusesAProxyThatCannotDeploy() external {
        RegistryBeaconProxyParams memory params = unlivedParams();
        MockCloneableV2 implementation = new MockCloneableV2();
        vm.mockCall(
            UNLIVED_BEACON,
            abi.encodeWithSelector(UpgradeableBeacon.implementation.selector),
            abi.encode(address(0x1A9E))
        );
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyLocalDeployFailed.selector,
                params.registry,
                params.authority,
                params.beaconName
            )
        );
        this.externalRuntimeCode(params, UNLIVED_BEACON, address(implementation), address(implementation).code);
    }

    function testCheckBeaconAcceptsTheBoundBeacon() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
    }

    function testCheckBeaconRefusesAnotherBeacon(address declared) external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address bound = params.beaconPerNetwork[0].beacon;
        vm.assume(declared != bound);
        params.beaconPerNetwork[0].beacon = declared;
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                declared,
                bound
            )
        );
        this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
    }

    function testBeaconOnNetworkAnswersEachChainsOwnEntry() external {
        RegistryBeaconProxyParams memory params = unlivedThreeChains();
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            assertEq(
                abi.encode(this.externalBeaconOnNetwork(params, params.beaconPerNetwork[i].chainId)),
                abi.encode(params.beaconPerNetwork[i])
            );
        }
    }

    function testBeaconOnNetworkRefusesAChainNotListed(uint256 chainId) external {
        RegistryBeaconProxyParams memory params = unlivedParams();
        params.beaconPerNetwork = threeChains();
        vm.assume(chainId != 42161 && chainId != 8453 && chainId != 137);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalBeaconOnNetwork(params, chainId);
    }

    function testBeaconOnNetworkRefusesAnEmptyList(uint256 chainId) external {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalBeaconOnNetwork(unlivedParams(), chainId);
    }

    /// `threeChains` with entry `duplicated % 3`'s chain listed again at `at % 4`, the second entry the same or not.
    function listedTwice(uint8 duplicated, uint8 at, bool same)
        internal
        pure
        returns (RegistryBeaconProxyParams memory, uint256)
    {
        RegistryBeaconOnNetwork[] memory three = threeChains();
        RegistryBeaconOnNetwork memory twice = three[duplicated % 3];
        if (!same) {
            twice = RegistryBeaconOnNetwork({
                chainId: twice.chainId,
                beacon: address(0xBEAC4),
                codeHash: keccak256("other"),
                proxyCodeHash: bytes32(0),
                proxyRuntimeCode: "",
                implementation: address(0x1A94)
            });
        }
        RegistryBeaconOnNetwork[] memory four = new RegistryBeaconOnNetwork[](4);
        uint256 insertAt = at % 4;
        uint256 k = 0;
        for (uint256 i = 0; i < 4; i++) {
            four[i] = i == insertAt ? twice : three[k++];
        }
        RegistryBeaconProxyParams memory params = unlivedParams();
        params.beaconPerNetwork = four;
        return (params, twice.chainId);
    }

    /// A chain listed twice is refused whether the entries agree or not, and wherever the second one sits.
    function testBeaconOnNetworkRefusesAChainListedTwice(uint8 duplicated, uint8 at, bool same) external {
        (RegistryBeaconProxyParams memory params, uint256 chainId) = listedTwice(duplicated, at, same);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconListedTwice.selector, chainId
            )
        );
        this.externalBeaconOnNetwork(params, chainId);
    }

    function testNarrowedToNetworkNarrowsToEachChainsOwnEntryLeavingEveryOtherFieldUnchanged() external {
        RegistryBeaconProxyParams memory params = unlivedThreeChains();
        bytes memory before = abi.encode(params);
        for (uint256 i = 0; i < params.beaconPerNetwork.length; i++) {
            RegistryBeaconProxyParams memory expected = copy(params);
            expected.beaconPerNetwork = new RegistryBeaconOnNetwork[](1);
            expected.beaconPerNetwork[0] = params.beaconPerNetwork[i];
            assertEq(
                abi.encode(this.externalNarrowedToNetwork(params, params.beaconPerNetwork[i].chainId)),
                abi.encode(expected)
            );
        }
        assertEq(abi.encode(params), before);
    }

    function testNarrowedToNetworkRefusesAChainNotListed(uint256 chainId) external {
        RegistryBeaconProxyParams memory params = unlivedParams();
        params.beaconPerNetwork = threeChains();
        vm.assume(chainId != 42161 && chainId != 8453 && chainId != 137);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalNarrowedToNetwork(params, chainId);
    }

    function testNarrowedToNetworkRefusesAnEmptyList(uint256 chainId) external {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalNarrowedToNetwork(unlivedParams(), chainId);
    }

    /// A chain listed twice is refused whether the entries agree or not, and wherever the second one sits.
    function testNarrowedToNetworkRefusesAChainListedTwice(uint8 duplicated, uint8 at, bool same) external {
        (RegistryBeaconProxyParams memory params, uint256 chainId) = listedTwice(duplicated, at, same);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconListedTwice.selector, chainId
            )
        );
        this.externalNarrowedToNetwork(params, chainId);
    }

    /// Three chains, each binding the name to its own live beacon: on each the check passes, and refuses a binding to
    /// another chain's beacon naming the one this chain declares.
    function testCheckBeaconReadsTheCurrentChainsBeacon() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        uint256[3] memory chainIds = [uint256(42161), 8453, 137];
        address[3] memory beacons = [
            address(new UpgradeableBeacon(address(new MockCloneableV2()), address(this))),
            address(new MockOwnable2StepBeacon(address(new MockCloneableV2()), address(this))),
            address(new UpgradeableBeacon(address(new MockCloneableV2()), address(0xB0B)))
        ];
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](3);
        for (uint256 i = 0; i < 3; i++) {
            params.beaconPerNetwork[i] = LibRegistryBeaconProxyTest.onNetwork(vm, params, chainIds[i], beacons[i]);
        }
        for (uint256 i = 0; i < 3; i++) {
            vm.chainId(chainIds[i]);
            vm.warp(block.timestamp + 1);
            LibRegistryBeaconProxyTest.bind(vm, params.registry, beacons[i]);
            this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);

            address other = beacons[(i + 1) % 3];
            vm.warp(block.timestamp + 1);
            LibRegistryBeaconProxyTest.bind(vm, params.registry, other);
            vm.expectRevert(
                abi.encodeWithSelector(
                    LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconMismatch.selector,
                    LibRainDeploy.ARBITRUM_ONE,
                    beacons[i],
                    other
                )
            );
            this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
        }
    }

    function testCheckBeaconRefusesAChainNotListed(uint64 chainId) external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        vm.assume(chainId != 0 && chainId != block.chainid);
        vm.chainId(chainId);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
    }

    function testCheckBeaconRefusesTheCurrentChainListedTwice() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        RegistryBeaconOnNetwork[] memory twice = new RegistryBeaconOnNetwork[](2);
        twice[0] = params.beaconPerNetwork[0];
        twice[1] = params.beaconPerNetwork[0];
        params.beaconPerNetwork = twice;
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconListedTwice.selector, block.chainid
            )
        );
        this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
    }

    function testCheckBeaconRefusesACodeHashMismatch(bytes32 declared) external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address beacon = params.beaconPerNetwork[0].beacon;
        vm.assume(declared != beacon.codehash);
        params.beaconPerNetwork[0].codeHash = declared;
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconCodeHashMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                beacon,
                declared,
                beacon.codehash
            )
        );
        this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
    }

    function testCheckBeaconRefusesABeaconWhoseCodeChanged() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address beacon = params.beaconPerNetwork[0].beacon;
        bytes32 declared = beacon.codehash;
        vm.etch(beacon, type(MockOwnable2StepBeacon).runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconCodeHashMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                beacon,
                declared,
                keccak256(type(MockOwnable2StepBeacon).runtimeCode)
            )
        );
        this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
    }

    function testCheckBeaconRefusesABoundBeaconWithoutCode() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address beacon = params.beaconPerNetwork[0].beacon;
        bytes32 declared = beacon.codehash;
        vm.etch(beacon, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconCodeHashMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                beacon,
                declared,
                beacon.codehash
            )
        );
        this.externalCheckBeacon(LibRainDeploy.ARBITRUM_ONE, params);
    }

    /// A beacon without code is refused even when it is declared at the code hash it has.
    function testRegistryBeaconProxyDeployStepRefusesABeaconWithoutCodeDeclaredAtItsHash(address codeless) external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        assumeNotForgeAddress(codeless);
        vm.assume(codeless.code.length == 0 && uint160(codeless) > 0xffff);
        vm.warp(block.timestamp + 1);
        LibRegistryBeaconProxyTest.bind(vm, params.registry, codeless);
        params.beaconPerNetwork = LibRegistryBeaconProxyTest.onlyOn(
            vm, params, block.chainid, codeless, params.beaconPerNetwork[0].implementation
        );
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        vm.expectRevert(abi.encodeWithSelector(ZeroBeaconCodeSize.selector));
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(expected.code.length, 0);
    }

    function testRegistryBeaconProxyDeployStepRefusesACodeHashMismatch(bytes32 declared) external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address beacon = params.beaconPerNetwork[0].beacon;
        vm.assume(declared != beacon.codehash);
        params.beaconPerNetwork[0].codeHash = declared;
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconCodeHashMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                beacon,
                declared,
                beacon.codehash
            )
        );
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(expected.code.length, 0);
    }

    function testRegistryBeaconProxyDeployStepRefusesAChainNotListed(uint64 chainId) external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        vm.assume(chainId != 0 && chainId != block.chainid);
        vm.chainId(chainId);
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, chainId
            )
        );
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(expected.code.length, 0);
    }

    function testRegistryBeaconProxyDeployStepDeploysTheDerivedAddress() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address deployed = this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(deployed, LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params));
        assertEq(deployed.code, LibRegistryBeaconProxyTest.runtimeOf(vm, params));
        assertEq(MockCloneableV2(deployed).sInitData(), TEST_DATA);
    }

    function testRegistryBeaconProxyDeployStepWithOneBeaconListedPerChainDeploysOneProxyOnEach() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address beacon = params.beaconPerNetwork[0].beacon;
        uint256[3] memory chainIds = [uint256(42161), 8453, 137];
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](3);
        for (uint256 i = 0; i < 3; i++) {
            params.beaconPerNetwork[i] = LibRegistryBeaconProxyTest.onNetwork(vm, params, chainIds[i], beacon);
        }
        bytes memory expectedCode = LibRegistryBeaconProxyTest.runtimeOf(vm, params);
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        uint256 state = vm.snapshotState();
        for (uint256 i = 0; i < 3; i++) {
            vm.chainId(chainIds[i]);
            address deployed = this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
            assertEq(deployed, expected);
            assertEq(deployed.code, expectedCode);
            assertTrue(vm.revertToState(state));
        }
    }

    function testRegistryBeaconProxyDeployStepDeploysEachChainsOwnBeaconAtOneAddress() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        uint256[3] memory chainIds = [uint256(42161), 8453, 137];
        address[3] memory beacons = [
            params.beaconPerNetwork[0].beacon,
            address(new MockOwnable2StepBeacon(address(new MockCloneableV2()), address(this))),
            address(new UpgradeableBeacon(address(new MockCloneableV2()), address(0xB0B)))
        ];
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](3);
        for (uint256 i = 0; i < 3; i++) {
            params.beaconPerNetwork[i] = LibRegistryBeaconProxyTest.onNetwork(vm, params, chainIds[i], beacons[i]);
        }
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        uint256 state = vm.snapshotState();
        for (uint256 i = 0; i < 3; i++) {
            vm.chainId(chainIds[i]);
            vm.warp(block.timestamp + 1);
            LibRegistryBeaconProxyTest.bind(vm, params.registry, beacons[i]);
            bytes memory simulated = LibRegistryBeaconProxyTest.runtimeOnChain(
                vm, params, LibRegistryBeaconProxyTest.dependenciesOf(params), chainIds[i]
            );
            address deployed = this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
            assertEq(deployed, expected);
            assertEq(deployed.code, simulated);
            assertTrue(vm.revertToState(state));
        }
    }

    function testRegistryBeaconProxyDeployStepReturnsWhereTheFactoryDeployed() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address elsewhere =
            address(uint160(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params)) + 1);
        vm.mockCall(
            params.factory,
            abi.encodeWithSelector(ICloneableFactoryV7.registryBeaconProxy.selector),
            abi.encode(elsewhere)
        );
        address deployed = this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(deployed, elsewhere);
    }

    function testRegistryBeaconProxyDeployStepStopsItsBroadcast() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        vm.startBroadcast(DEPLOYER);
        vm.stopBroadcast();
    }

    function testRegistryBeaconProxyDeployStepPredictionMismatchReverts() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        address predicted = address(uint160(expected) + 1);
        vm.mockCall(
            params.factory,
            abi.encodeWithSelector(ICloneableFactoryV7.predictRegistryBeaconProxyAddress.selector),
            abi.encode(predicted)
        );
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyFactoryPredictionMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                params.factory,
                expected,
                predicted
            )
        );
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(expected.code.length, 0);
    }

    function testRegistryBeaconProxyDeployStepRefusesABindingToAnotherBeacon() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address bound = address(new UpgradeableBeacon(address(new MockCloneableV2()), address(this)));
        vm.warp(block.timestamp + 1);
        LibRegistryBeaconProxyTest.bind(vm, params.registry, bound);
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconMismatch.selector,
                LibRainDeploy.ARBITRUM_ONE,
                params.beaconPerNetwork[0].beacon,
                bound
            )
        );
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(expected.code.length, 0);
    }

    function testRegistryBeaconProxyDeployStepRefusesABindingNotTypedAddress() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        vm.warp(block.timestamp + 1);
        vm.prank(params.authority);
        IConfigRegistryV5(params.registry)
            .registerV5(
                params.authority, params.beaconName, "uint256", abi.encode(params.beaconPerNetwork[0].beacon), ""
            );
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconBindingTypeMismatch.selector,
                params.registry,
                params.authority,
                params.beaconName,
                keccak256("uint256")
            )
        );
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(expected.code.length, 0);
    }

    /// Refused even when declared at the code hash the delegation gives it.
    function testRegistryBeaconProxyDeployStepRefusesADelegatedBeacon(address delegate) external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address beacon = params.beaconPerNetwork[0].beacon;
        vm.etch(beacon, abi.encodePacked(hex"ef0100", delegate));
        params.beaconPerNetwork[0].codeHash = beacon.codehash;
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params);
        vm.expectRevert(abi.encodeWithSelector(DelegatedBeacon.selector));
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(expected.code.length, 0);
    }

    function testRegistryBeaconProxyDeployStepRefusesTheDeployKeySeated() external {
        RegistryBeaconProxyParams memory params =
            liveParams(address(new MockOriginOwnedCloneable()), abi.encode(address(0)));
        expectSeatsDeployKey(params);
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
    }

    function testRegistryBeaconProxyDeployStepAcceptsAnotherOwner(address owner) external {
        vm.assume(owner != DEPLOYER && owner != address(0));
        RegistryBeaconProxyParams memory params = liveParams(address(new MockOriginOwnedCloneable()), abi.encode(owner));
        address deployed = this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(MockOriginOwnedCloneable(deployed).owner(), owner);
    }

    function testRegistryBeaconProxyDeployStepAcceptsAnOwnerThatDoesNotAnswer(bool short) external {
        RegistryBeaconProxyParams memory params =
            liveParams(address(new MockMisansweringOwnerCloneable()), abi.encode(short));
        address deployed = this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
        assertEq(deployed, LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params));
        (bool answered, bytes memory owner) = deployed.staticcall(abi.encodeWithSignature("owner()"));
        assertEq(answered, short);
        assertEq(owner.length, short ? 0x1f : 0x20);
        assertEq(owner, short ? owner : abi.encode(DEPLOYER));
    }

    function testRegistryBeaconProxyDeployStepRefusesTheDeployKeyUnderDirtyHighBits(uint96 high) external {
        vm.assume(high != 0);
        RegistryBeaconProxyParams memory params = liveParams(address(new MockDirtyOwnerCloneable()), abi.encode(high));
        expectSeatsDeployKey(params);
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
    }

    function testRegistryBeaconProxyDeployStepRefusesTheDeployKeyInALongerAnswer(bytes32 trailing) external {
        RegistryBeaconProxyParams memory params =
            liveParams(address(new MockLongOwnerCloneable()), abi.encode(trailing));
        expectSeatsDeployKey(params);
        this.externalDeployStep(LibRainDeploy.ARBITRUM_ONE, DEPLOYER, abi.encode(params));
    }

    function externalDeployStepLocally(bytes memory paramsData) external returns (address) {
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStepLocally(vm, address(this), paramsData);
    }

    function testRegistryBeaconProxyDeployStepLocallyPointsTheProxyAtTheDeclaredBeaconLeftAsPlaced(address owner)
        external
    {
        vm.assume(owner != address(0));
        address implementation = address(new MockCloneableV2());
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, implementation, owner, TEST_DATA, TEST_SALT);
        address beacon = params.beaconPerNetwork[0].beacon;
        bytes32 beaconCodeHash = beacon.codehash;
        address proxy = this.externalDeployStepLocally(abi.encode(params));
        assertEq(address(uint160(uint256(vm.load(proxy, ERC1967Utils.BEACON_SLOT)))), beacon, "beacon slot");
        assertEq(UpgradeableBeacon(beacon).owner(), owner, "beacon owner");
        assertEq(UpgradeableBeacon(beacon).implementation(), implementation, "beacon implementation");
        assertEq(beacon.codehash, beaconCodeHash, "beacon code");
        assertEq(MockCloneableV2(proxy).sInitData(), TEST_DATA, "init data");
    }

    /// `owner`'s beacon serving an implementation that cannot initialize, its entry naming a `MockCloneableV2`.
    function paramsOverAnotherImplementation(address owner) internal returns (RegistryBeaconProxyParams memory) {
        address served = address(new MockCloneableV2());
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, served, owner, TEST_DATA, TEST_SALT);
        params.beaconPerNetwork[0] = LibRegistryBeaconProxyTest.onNetwork(
            vm, params, block.chainid, params.beaconPerNetwork[0].beacon, address(new MockCloneableV2())
        );
        vm.etch(served, hex"fe");
        return params;
    }

    function testRegistryBeaconProxyDeployStepLocallyUpgradesTheBeaconToTheEntrysImplementation(address owner)
        external
    {
        vm.assume(owner != address(0));
        RegistryBeaconProxyParams memory params = paramsOverAnotherImplementation(owner);
        address beacon = params.beaconPerNetwork[0].beacon;
        address declared = params.beaconPerNetwork[0].implementation;
        address proxy = this.externalDeployStepLocally(abi.encode(params));
        assertEq(UpgradeableBeacon(beacon).implementation(), declared, "beacon implementation");
        assertEq(UpgradeableBeacon(beacon).owner(), owner, "beacon owner");
        assertEq(MockCloneableV2(proxy).sInitData(), TEST_DATA, "init data");
    }

    function testRegistryBeaconProxyDeployStepLocallyLeavesABeaconServingTheEntrysImplementation() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        vm.expectCall(
            params.beaconPerNetwork[0].beacon, abi.encodeWithSelector(UpgradeableBeacon.upgradeTo.selector), 0
        );
        this.externalDeployStepLocally(abi.encode(params));
    }

    function testRegistryBeaconProxyDeployStepLocallyRestoresTheCallersPrankAcrossAnUpgrade(
        address sender,
        address origin
    ) external {
        RegistryBeaconProxyParams memory params = paramsOverAnotherImplementation(address(this));
        address beacon = params.beaconPerNetwork[0].beacon;
        vm.startPrank(sender, origin);
        LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStepLocally(vm, address(this), abi.encode(params));
        (VmSafe.CallerMode mode, address prankSender, address prankOrigin) = vm.readCallers();
        vm.stopPrank();
        assertEq(uint256(mode), uint256(VmSafe.CallerMode.RecurrentPrank), "mode");
        assertEq(prankSender, sender, "sender");
        assertEq(prankOrigin, origin, "origin");
        assertEq(UpgradeableBeacon(beacon).implementation(), params.beaconPerNetwork[0].implementation);
    }

    function testRegistryBeaconProxyDeployStepLocallyRefusesAnUnplacedBeacon() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        address beacon = params.beaconPerNetwork[0].beacon;
        vm.etch(beacon, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyBeaconNotPlaced.selector, block.chainid, beacon
            )
        );
        this.externalDeployStepLocally(abi.encode(params));
    }

    function testRegistryBeaconProxyDeployStepLocallyRefusesAProxyWhoseConstructorFails() external {
        RegistryBeaconProxyParams memory params = liveParams(address(new MockCloneableV2()), TEST_DATA);
        vm.mockCall(
            params.beaconPerNetwork[0].beacon,
            abi.encodeWithSelector(UpgradeableBeacon.implementation.selector),
            abi.encode(address(0x1A9E))
        );
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyLocalDeployFailed.selector,
                params.registry,
                params.authority,
                params.beaconName
            )
        );
        this.externalDeployStepLocally(abi.encode(params));
    }
}
