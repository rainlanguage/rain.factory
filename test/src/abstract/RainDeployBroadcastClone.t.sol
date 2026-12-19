// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {SuiteSeatsDeployKey} from "rain-deploy-0.1.62/src/abstract/RainDeployBroadcast.sol";
import {DeploySuite} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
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
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockChainGatedCloneable} from "../../concrete/MockChainGatedCloneable.sol";
import {
    OriginOwnedCloneDeploy,
    originOwnedCloneNetworks,
    originOwnedCloneSetup
} from "../../concrete/OriginOwnedCloneDeploy.sol";
import {LibLazyBytes} from "rain-deploy-0.1.62/src/lib/LibLazyBytes.sol";
import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title RainDeployBroadcastCloneTest
/// @notice `broadcastSuite` and the seat check over clone and per-network clone suites.
contract RainDeployBroadcastCloneTest is Test {
    OriginOwnedCloneDeploy internal sDeploy;

    function setUp() external {
        sDeploy = new OriginOwnedCloneDeploy();
    }

    function forkVm() internal returns (Vm) {
        return Vm(address(new LocalForkVm()));
    }

    function onlyArbitrumNetwork() internal pure returns (string[] memory) {
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return networks;
    }

    /// A per-network release of the origin-owned clone on Arbitrum One and Base, seating `arbitrumOwner` and
    /// `baseOwner`, or the initialization's origin where either is zero.
    /// It is keyed by the declared release because `broadcastSuite` refuses an undeclared key first.
    function originOwnedCloneSuite(address arbitrumOwner, address baseOwner)
        internal
        pure
        returns (DeploySuite memory)
    {
        (address factory, address implementation, DeployDependency[] memory dependencies) = originOwnedCloneSetup();
        CloneNetworks memory clones = CloneNetworks({
            factory: factory, implementation: implementation, salt: bytes32(uint256(7)), networks: new ChainDeploy[](2)
        });
        clones.networks[0] = ChainDeploy({chainId: 42161, data: abi.encode(arbitrumOwner), deployedAddress: address(0)});
        clones.networks[1] = ChainDeploy({chainId: 8453, data: abi.encode(baseOwner), deployedAddress: address(0)});
        for (uint256 i = 0; i < clones.networks.length; i++) {
            clones.networks[i].deployedAddress =
                LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, i));
        }
        bytes memory runtimeCode = LibRainDeployClone.cloneRuntimeCode(implementation);
        return DeploySuite({
            suite: "origin-owned-clone",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(implementation)),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(runtimeCode),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, abi.encode(clones))),
            networks: originOwnedCloneNetworks(),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// @param suite A per-network suite.
    /// @return The suite recording its Arbitrum One entry alone.
    function onlyArbitrum(DeploySuite memory suite) internal view returns (DeploySuite memory) {
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneNetworks));
        ChainDeploy memory arbitrum = clones.networks[0];
        clones.networks = new ChainDeploy[](1);
        clones.networks[0] = arbitrum;
        return LibRainDeployCloneMechanism.withPayload(suite, abi.encode(clones));
    }

    function testBroadcastRefusesAPerNetworkSuiteWhoseSecondCloneSeatsTheDeployKey() external {
        DeploySuite memory suite = originOwnedCloneSuite(address(0xB0B), address(0));
        address seating = sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 8453);
        vm.expectRevert(abi.encodeWithSelector(SuiteSeatsDeployKey.selector, suite.suite, seating));
        sDeploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(suite), new string[](0), 1);
    }

    function testBroadcastRefusesAPerNetworkSuiteWhoseFirstCloneSeatsTheDeployKey() external {
        DeploySuite memory suite = originOwnedCloneSuite(address(0), address(0xB0B));
        address seating = sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 42161);
        vm.expectRevert(abi.encodeWithSelector(SuiteSeatsDeployKey.selector, suite.suite, seating));
        sDeploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(suite), new string[](0), 1);
    }

    function testBroadcastOfAPerNetworkSuiteSeatingOthersReachesTheNetworkRefusal() external {
        DeploySuite memory suite = originOwnedCloneSuite(address(0xB0B), address(0xCAFE));
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
        sDeploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(suite), new string[](0), 1);
    }

    function testSeatCheckReadsAOneNetworkCloneSuiteOnlyUnderItsOwnNetwork() external {
        DeploySuite memory suite = onlyArbitrum(originOwnedCloneSuite(address(0xB0B), address(0xB0B)));
        sDeploy.externalCheckSeatsNoDeployKey(
            forkVm(), LibEncodableDeploySuite.encodable(suite), onlyArbitrumNetwork(), vm.addr(1)
        );
    }

    /// Each network's clone is initialized under that network's chain id alone: an implementation refusing any
    /// other chain id passes the check under both.
    function testSeatCheckInitializesEachPerNetworkCloneOnlyUnderItsOwnChainId() external {
        sDeploy.externalCheckSeatsNoDeployKey(
            forkVm(), LibEncodableDeploySuite.encodable(chainGatedCloneSuite()), originOwnedCloneNetworks(), vm.addr(1)
        );
    }

    /// The local derivation initializes each network's clone under that network's chain id, leaves both, and
    /// restores the caller's chain id.
    function testDeployLocallyInitializesEachPerNetworkCloneUnderItsOwnChainId() external {
        DeploySuite memory suite = chainGatedCloneSuite();
        vm.chainId(1);
        address[] memory deployed = sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(suite));
        assertEq(block.chainid, 1);
        assertEq(deployed.length, 2);
        assertEq(deployed[0], sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 42161));
        assertEq(deployed[1], sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 8453));
        assertEq(deployed[0].code, suite.storedRuntimeCode.get());
        assertEq(deployed[1].code, suite.storedRuntimeCode.get());
    }

    /// The origin-owned per-network suite over `MockChainGatedCloneable`, each network's init data naming its own
    /// chain id, the implementation declared an external deployment of `sDeploy`.
    function chainGatedCloneSuite() internal returns (DeploySuite memory) {
        DeploySuite memory suite = originOwnedCloneSuite(address(0xB0B), address(0xB0B));
        CloneNetworks memory clones = abi.decode(LibRainDeployCloneMechanism.payload(suite), (CloneNetworks));
        address implementation = LibRainDeploy.zoltuAddress(type(MockChainGatedCloneable).creationCode);
        address replaced = clones.implementation;
        clones.implementation = implementation;
        clones.networks[0].data = abi.encode(uint256(42161));
        clones.networks[1].data = abi.encode(uint256(8453));
        for (uint256 i = 0; i < clones.networks.length; i++) {
            clones.networks[i].deployedAddress =
                LibRainDeployClone.cloneDeployedAddress(LibRainDeployClone.cloneNetworkParams(clones, i));
        }
        suite = LibRainDeployCloneMechanism.withPayload(suite, abi.encode(clones));
        suite.creationCode = LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(implementation));
        suite.storedRuntimeCode = LibLazyBytes.inlined(LibRainDeployClone.cloneRuntimeCode(implementation));
        suite.storedBytecodeHash = keccak256(suite.storedRuntimeCode.get());
        DeployDependency memory chainGated = DeployDependency({
            deployedAddress: implementation, codeHash: keccak256(type(MockChainGatedCloneable).runtimeCode)
        });
        NetworkDependency[] memory dependencies = suite.dependencies.get();
        for (uint256 i = 0; i < dependencies.length; i++) {
            if (dependencies[i].dependency.deployedAddress == replaced) {
                dependencies[i].dependency = chainGated;
            }
        }
        suite.dependencies = LibLazyBytes.inlined(dependencies);
        sDeploy.addExternalDeployment(
            LibExternalDeployments.encodableAt(implementation, type(MockChainGatedCloneable).runtimeCode)
        );
        return suite;
    }

    /// The origin-owned clone at one address on every network, seating `named`, or the initialization's origin
    /// when `named` is zero.
    /// It is keyed by the declared release because `broadcastSuite` refuses an undeclared key first.
    function singleOriginOwnedCloneSuite(address named) internal pure returns (DeploySuite memory) {
        (address factory, address implementation, DeployDependency[] memory dependencies) = originOwnedCloneSetup();
        CloneParams memory params = CloneParams({
            factory: factory, implementation: implementation, data: abi.encode(named), salt: bytes32(uint256(7))
        });
        bytes memory runtimeCode = LibRainDeployClone.cloneRuntimeCode(implementation);
        return DeploySuite({
            suite: "origin-owned-clone",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(implementation)),
            storedDeployedAddress: LibRainDeployClone.cloneDeployedAddress(params),
            storedBytecodeHash: keccak256(runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(runtimeCode),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_MECHANISM, abi.encode(params))),
            networks: originOwnedCloneNetworks(),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    function testBroadcastRefusesASingleCloneSuiteThatSeatsTheDeployKey() external {
        DeploySuite memory suite = singleOriginOwnedCloneSuite(address(0));
        vm.expectRevert(abi.encodeWithSelector(SuiteSeatsDeployKey.selector, suite.suite, suite.storedDeployedAddress));
        sDeploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(suite), new string[](0), 1);
    }

    function testBroadcastOfASingleCloneSuiteSeatingAnotherReachesTheNetworkRefusal() external {
        DeploySuite memory suite = singleOriginOwnedCloneSuite(address(0xB0B));
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
        sDeploy.externalBroadcastSuite(LibEncodableDeploySuite.encodable(suite), new string[](0), 1);
    }

    function testSeatCheckOfASingleCloneSuiteLeavesNothingDeployed() external {
        DeploySuite memory suite = singleOriginOwnedCloneSuite(address(0xB0B));
        sDeploy.externalCheckSeatsNoDeployKey(
            forkVm(), LibEncodableDeploySuite.encodable(suite), originOwnedCloneNetworks(), vm.addr(1)
        );
        assertEq(suite.storedDeployedAddress.code.length, 0);
        assertEq(suite.dependencies.get()[0].dependency.deployedAddress.code.length, 0);
        assertEq(suite.dependencies.get()[1].dependency.deployedAddress.code.length, 0);
    }
}
