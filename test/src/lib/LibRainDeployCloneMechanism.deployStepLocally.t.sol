// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {ERC1967Utils} from "@openzeppelin-contracts-5.7.0/proxy/ERC1967/ERC1967Utils.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {IERC5313} from "@openzeppelin-contracts-5.7.0/interfaces/IERC5313.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeployMechanismHandler,
    DeploySuite
} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";
import {TestCloneFactory} from "../../../src/test/TestCloneFactory.sol";
import {CloneDeploy} from "../../../src/lib/LibRainDeployClone.sol";
import {BeaconProxyDeploy, LibRainDeployBeaconProxy} from "../../../src/lib/LibRainDeployBeaconProxy.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    BEACON_PROXY_MECHANISM,
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    CLONE_MECHANISM,
    CLONE_PER_NETWORK_MECHANISM,
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {MockOriginOwnedCloneable} from "../../concrete/MockOriginOwnedCloneable.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";

/// @title LibRainDeployCloneMechanismDeployStepLocallyTest
/// @notice Each mechanism's `deployStepLocally` under the deploy key as sender and origin, against its `deployStep`.
contract LibRainDeployCloneMechanismDeployStepLocallyTest is Test {
    address constant DEPLOYER = address(0xD3910E8);

    bytes32 constant SALT = bytes32(uint256(7));

    string constant SUITE = "deploy-step-locally";

    bytes internal sData;

    function initDataOf(uint256) internal view returns (bytes memory) {
        return sData;
    }

    function declaration() internal view returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployCloneMechanism.extend(d);
        return d;
    }

    function handlerOf(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (DeployMechanismHandler memory)
    {
        return d.mechanisms[
            LibRainDeployDeclaration.mechanismIndexById(
                d, LibRainDeployCloneMechanism.mechanismTag(suite.mechanismData.get()), suite.suite
            )
        ];
    }

    function externalDeployStep(EncodableDeploySuite memory suiteEncoded) external returns (address) {
        DeploySuite memory suite = suiteEncoded.lazy();
        DeployDeclaration memory d = declaration();
        DeployMechanismHandler memory h = handlerOf(d, suite);
        return
            h.deployStep(d, suite)(vm, LibRainDeploy.ARBITRUM_ONE, DEPLOYER, h.deployStepData(d, suite, block.chainid));
    }

    function expectedAddress(DeploySuite memory suite) internal view returns (address) {
        DeployDeclaration memory d = declaration();
        return handlerOf(d, suite).deployedAddress(d, suite, block.chainid);
    }

    function chainIds() internal view returns (uint256[] memory) {
        uint256[] memory ids = new uint256[](2);
        ids[0] = block.chainid;
        ids[1] = 137;
        return ids;
    }

    function cloneDeploy(address implementation, bytes memory data, bool perNetwork)
        internal
        returns (CloneDeploy memory)
    {
        sData = data;
        address factory = address(new TestCloneFactory());
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = DeployDependency({deployedAddress: factory, codeHash: keccak256(factory.code)});
        dependencies[1] = DeployDependency({deployedAddress: implementation, codeHash: keccak256(implementation.code)});
        return CloneDeploy({
            suite: SUITE,
            factory: factory,
            implementation: implementation,
            data: perNetwork ? bytes("") : data,
            initDataPerNetwork: perNetwork,
            initData: initDataOf,
            salt: SALT,
            dependencies: LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
        });
    }

    function cloneSuite(bytes memory data, bool perNetwork) internal returns (DeploySuite memory) {
        return LibRainDeployCloneMechanism.cloneSuite(
            cloneDeploy(address(new MockOriginOwnedCloneable()), data, perNetwork), chainIds()
        );
    }

    function beaconProxySuite(bytes memory data, bool perNetwork) internal returns (DeploySuite memory) {
        address implementation = address(new MockOriginOwnedCloneable());
        address beacon = address(new UpgradeableBeacon(implementation, address(this)));
        CloneDeploy memory clone = cloneDeploy(beacon, data, perNetwork);
        BeaconProxyDeploy memory proxy = BeaconProxyDeploy({
            suite: clone.suite,
            factory: clone.factory,
            beacon: beacon,
            data: clone.data,
            initDataPerNetwork: clone.initDataPerNetwork,
            initData: clone.initData,
            salt: clone.salt,
            dependencies: clone.dependencies,
            runtimeCode: LibRainDeployBeaconProxy.beaconProxyRuntimeCode(
                vm, beacon, implementation, implementation.code
            )
        });
        return LibRainDeployCloneMechanism.beaconProxySuite(proxy, chainIds());
    }

    function registryBeaconProxySuite(bytes memory data) internal returns (DeploySuite memory) {
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, address(new MockOriginOwnedCloneable()), address(this), data, SALT);
        return LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(SUITE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params))
        );
    }

    /// The real step's address, code, owner and ERC-1967 beacon slot, its state reverted.
    function broadcastStep(DeploySuite memory suite) internal returns (address, bytes memory, address, bytes32) {
        uint256 state = vm.snapshotState();
        address deployed = this.externalDeployStep(LibEncodableDeploySuite.encodable(suite));
        bytes memory code = deployed.code;
        address seated = IERC5313(deployed).owner();
        bytes32 beaconSlot = vm.load(deployed, ERC1967Utils.BEACON_SLOT);
        assertTrue(vm.revertToState(state));
        return (deployed, code, seated, beaconSlot);
    }

    function localStep(DeploySuite memory suite) internal returns (address) {
        DeployDeclaration memory d = declaration();
        DeployMechanismHandler memory h = handlerOf(d, suite);
        bytes memory data = h.deployStepData(d, suite, block.chainid);
        vm.startPrank(DEPLOYER, DEPLOYER);
        address deployed = h.deployStepLocally(d, suite)(vm, DEPLOYER, data);
        (VmSafe.CallerMode mode, address sender, address origin) = vm.readCallers();
        vm.stopPrank();
        assertEq(uint256(mode), uint256(VmSafe.CallerMode.RecurrentPrank));
        assertEq(sender, DEPLOYER);
        assertEq(origin, DEPLOYER);
        return deployed;
    }

    function checkLocalStepMatchesBroadcastStep(DeploySuite memory suite, bytes32 id) internal returns (address) {
        assertEq(LibRainDeployCloneMechanism.mechanismTag(suite.mechanismData.get()), id);
        (address deployed, bytes memory code, address seated, bytes32 beaconSlot) = broadcastStep(suite);
        address local = localStep(suite);
        assertEq(local, deployed);
        assertEq(local.code, code);
        assertEq(IERC5313(local).owner(), seated);
        assertEq(vm.load(local, ERC1967Utils.BEACON_SLOT), beaconSlot, "beacon slot");
        return local;
    }

    function checkLocalStepSeatsTheDeployKeyTheBroadcastStepRefuses(
        DeploySuite memory suite,
        bytes32 id,
        bytes4 refusal
    ) internal {
        assertEq(LibRainDeployCloneMechanism.mechanismTag(suite.mechanismData.get()), id);
        address expected = expectedAddress(suite);
        vm.expectRevert(abi.encodeWithSelector(refusal, LibRainDeploy.ARBITRUM_ONE, expected));
        this.externalDeployStep(LibEncodableDeploySuite.encodable(suite));
        address local = localStep(suite);
        assertEq(local, expected);
        assertEq(IERC5313(local).owner(), DEPLOYER);
    }

    function testCloneLocalStepMatchesTheBroadcastStep(address owner) external {
        vm.assume(owner != address(0) && owner != DEPLOYER);
        address local = checkLocalStepMatchesBroadcastStep(cloneSuite(abi.encode(owner), false), CLONE_MECHANISM);
        assertEq(IERC5313(local).owner(), owner);
    }

    function testClonePerNetworkLocalStepMatchesTheBroadcastStep(address owner) external {
        vm.assume(owner != address(0) && owner != DEPLOYER);
        address local =
            checkLocalStepMatchesBroadcastStep(cloneSuite(abi.encode(owner), true), CLONE_PER_NETWORK_MECHANISM);
        assertEq(IERC5313(local).owner(), owner);
    }

    function testBeaconProxyLocalStepMatchesTheBroadcastStep(address owner) external {
        vm.assume(owner != address(0) && owner != DEPLOYER);
        address local =
            checkLocalStepMatchesBroadcastStep(beaconProxySuite(abi.encode(owner), false), BEACON_PROXY_MECHANISM);
        assertEq(IERC5313(local).owner(), owner);
    }

    function testBeaconProxyPerNetworkLocalStepMatchesTheBroadcastStep(address owner) external {
        vm.assume(owner != address(0) && owner != DEPLOYER);
        address local = checkLocalStepMatchesBroadcastStep(
            beaconProxySuite(abi.encode(owner), true), BEACON_PROXY_PER_NETWORK_MECHANISM
        );
        assertEq(IERC5313(local).owner(), owner);
    }

    function testRegistryBeaconProxyLocalStepMatchesTheBroadcastStep(address owner) external {
        vm.assume(owner != address(0) && owner != DEPLOYER);
        address local = checkLocalStepMatchesBroadcastStep(
            registryBeaconProxySuite(abi.encode(owner)), REGISTRY_BEACON_PROXY_MECHANISM
        );
        assertEq(IERC5313(local).owner(), owner);
        assertNotEq(vm.load(local, ERC1967Utils.BEACON_SLOT), bytes32(0), "beacon slot written");
    }

    function testCloneLocalStepSeatsTheDeployKeyAsTheBroadcastStepDoes() external {
        address local = checkLocalStepMatchesBroadcastStep(cloneSuite(abi.encode(address(0)), false), CLONE_MECHANISM);
        assertEq(IERC5313(local).owner(), DEPLOYER);
    }

    function testClonePerNetworkLocalStepSeatsTheDeployKeyAsTheBroadcastStepDoes() external {
        address local =
            checkLocalStepMatchesBroadcastStep(cloneSuite(abi.encode(address(0)), true), CLONE_PER_NETWORK_MECHANISM);
        assertEq(IERC5313(local).owner(), DEPLOYER);
    }

    function testBeaconProxyLocalStepSeatsTheDeployKeyTheBroadcastStepRefuses() external {
        checkLocalStepSeatsTheDeployKeyTheBroadcastStepRefuses(
            beaconProxySuite(abi.encode(address(0)), false),
            BEACON_PROXY_MECHANISM,
            LibRainDeployBeaconProxy.BeaconProxySeatsDeployKey.selector
        );
    }

    function testBeaconProxyPerNetworkLocalStepSeatsTheDeployKeyTheBroadcastStepRefuses() external {
        checkLocalStepSeatsTheDeployKeyTheBroadcastStepRefuses(
            beaconProxySuite(abi.encode(address(0)), true),
            BEACON_PROXY_PER_NETWORK_MECHANISM,
            LibRainDeployBeaconProxy.BeaconProxySeatsDeployKey.selector
        );
    }

    function testRegistryBeaconProxyLocalStepSeatsTheDeployKeyTheBroadcastStepRefuses() external {
        checkLocalStepSeatsTheDeployKeyTheBroadcastStepRefuses(
            registryBeaconProxySuite(abi.encode(address(0))),
            REGISTRY_BEACON_PROXY_MECHANISM,
            LibRainDeployRegistryBeaconProxy.RegistryBeaconProxySeatsDeployKey.selector
        );
    }
}
