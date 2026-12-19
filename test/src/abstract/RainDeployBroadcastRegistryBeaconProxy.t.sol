// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {IERC5313} from "@openzeppelin-contracts-5.7.0/interfaces/IERC5313.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {SuiteSeatsDeployKey} from "rain-deploy-0.1.62/src/abstract/RainDeployBroadcast.sol";
import {DeploySuite} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";
import {MockOriginOwnedCloneable} from "../../concrete/MockOriginOwnedCloneable.sol";
import {OriginOwnedCloneDeploy, originOwnedCloneNetworks} from "../../concrete/OriginOwnedCloneDeploy.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {
    EncodableDeploySuite,
    EncodableExternalDeployment,
    LibEncodableDeploySuite
} from "../../lib/LibEncodableDeploySuite.sol";

/// @title RainDeployBroadcastRegistryBeaconProxyTest
/// @notice The local step and the seat check over a registry beacon proxy suite on Arbitrum One and Base whose
/// beacons serve different implementations of one init data: Arbitrum One's seats the initialization's origin, Base's
/// has no `owner()`.
contract RainDeployBroadcastRegistryBeaconProxyTest is Test {
    string constant SUITE = "registry-beacon-proxy@0_0_1";

    uint256 constant ARBITRUM_ONE_CHAIN_ID = 42161;

    uint256 constant BASE_CHAIN_ID = 8453;

    address constant DEPLOYER = address(0xD3910E8);

    OriginOwnedCloneDeploy internal sDeploy;

    bytes internal sParamsData;

    bytes internal sSuiteData;

    function setUp() external {
        sDeploy = new OriginOwnedCloneDeploy();
        RegistryBeaconProxyParams memory params = LibRegistryBeaconProxyTest.live(
            vm, address(new MockOriginOwnedCloneable()), address(this), abi.encode(address(0)), bytes32(uint256(5))
        );
        address arbitrumBeacon = params.beaconPerNetwork[0].beacon;
        address baseBeacon = address(new UpgradeableBeacon(address(new MockCloneableV2()), address(this)));
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](2);
        params.beaconPerNetwork[0] =
            LibRegistryBeaconProxyTest.onNetwork(vm, params, ARBITRUM_ONE_CHAIN_ID, arbitrumBeacon);
        params.beaconPerNetwork[1] = LibRegistryBeaconProxyTest.onNetwork(vm, params, BASE_CHAIN_ID, baseBeacon);
        sParamsData = abi.encode(params);
        DeploySuite memory suite = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            LibRegistryBeaconProxyTest.declared(SUITE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params))
        );
        suite.networks = originOwnedCloneNetworks();
        sSuiteData = abi.encode(LibEncodableDeploySuite.encodable(suite));
        EncodableExternalDeployment[] memory declared =
            LibEncodableDeploySuite.encodable(LibRegistryBeaconProxyTest.externalDeploymentsOf(params));
        for (uint256 i = 0; i < declared.length; i++) {
            sDeploy.addExternalDeployment(declared[i]);
        }
    }

    function storedParams() internal view returns (RegistryBeaconProxyParams memory) {
        return abi.decode(sParamsData, (RegistryBeaconProxyParams));
    }

    function storedSuite() internal view returns (DeploySuite memory) {
        return abi.decode(sSuiteData, (EncodableDeploySuite)).lazy();
    }

    function only(string memory network) internal pure returns (string[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = network;
        return networks;
    }

    /// The local step under `chainId`, the deploy key its sender and origin.
    function localStep(uint256 chainId) internal returns (address) {
        vm.chainId(chainId);
        vm.startPrank(DEPLOYER, DEPLOYER);
        address deployed = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStepLocally(
            vm, DEPLOYER, abi.encode(storedParams())
        );
        vm.stopPrank();
        return deployed;
    }

    function testLocalStepRunsEachChainsOwnImplementation() external {
        address expected = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(storedParams());
        uint256 state = vm.snapshotState();

        address arbitrum = localStep(ARBITRUM_ONE_CHAIN_ID);
        assertEq(arbitrum, expected);
        assertEq(IERC5313(arbitrum).owner(), DEPLOYER);
        assertTrue(vm.revertToState(state));

        address base = localStep(BASE_CHAIN_ID);
        assertEq(base, expected);
        assertEq(MockCloneableV2(base).sInitData(), abi.encode(address(0)));
        assertEq(MockCloneableV2(base).version(), 2);
        (bool answered,) = base.staticcall(abi.encodeCall(IERC5313.owner, ()));
        assertFalse(answered);
    }

    function testSeatCheckRefusesOnlyTheChainWhoseImplementationSeatsTheDeployKey() external {
        DeploySuite memory suite = storedSuite();
        bytes memory refusal =
            abi.encodeWithSelector(SuiteSeatsDeployKey.selector, suite.suite, suite.storedDeployedAddress);

        Vm forkVm = Vm(address(new LocalForkVm()));

        sDeploy.externalCheckSeatsNoDeployKey(
            forkVm, LibEncodableDeploySuite.encodable(suite), only(LibRainDeploy.BASE), DEPLOYER
        );

        vm.expectRevert(refusal);
        sDeploy.externalCheckSeatsNoDeployKey(
            forkVm, LibEncodableDeploySuite.encodable(suite), only(LibRainDeploy.ARBITRUM_ONE), DEPLOYER
        );

        string[] memory both = new string[](2);
        both[0] = LibRainDeploy.BASE;
        both[1] = LibRainDeploy.ARBITRUM_ONE;
        vm.expectRevert(refusal);
        sDeploy.externalCheckSeatsNoDeployKey(forkVm, LibEncodableDeploySuite.encodable(suite), both, DEPLOYER);
    }
}
