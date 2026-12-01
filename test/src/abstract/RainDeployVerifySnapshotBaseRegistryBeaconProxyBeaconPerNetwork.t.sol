// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {
    DeployCandidate,
    DeployDeclaration,
    DeployDependency,
    DeploySuite
} from "rain-deploy-0.1.45/src/abstract/RainDeploySuitesBase.sol";
import {DerivedDeploy} from "rain-deploy-0.1.45/src/abstract/RainDeployVerifyBase.sol";
import {RainDeployVerifySnapshotBase} from "rain-deploy-0.1.45/src/abstract/RainDeployVerifySnapshotBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.45/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.45/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";
import {MockOwnable2StepBeacon} from "../../concrete/MockOwnable2StepBeacon.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title RainDeployVerifySnapshotBaseRegistryBeaconProxyBeaconPerNetworkTest
/// @notice The snapshot group's derivation and internal consistency over one registry beacon proxy suite on Arbitrum
/// One, Base and Polygon, each chain on its own beacon.
contract RainDeployVerifySnapshotBaseRegistryBeaconProxyBeaconPerNetworkTest is RainDeployVerifySnapshotBase {
    string constant PROXY_SUITE = "registry-beacon-proxy@0_0_1";
    string constant PROXY_CANDIDATE = "registry-beacon-proxy";

    bytes internal sParamsData;
    bytes internal sCandidateData;

    function storedParams() internal view returns (RegistryBeaconProxyParams memory) {
        return abi.decode(sParamsData, (RegistryBeaconProxyParams));
    }

    function networks() internal pure returns (string[] memory) {
        string[] memory names = new string[](3);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.BASE;
        names[2] = LibRainDeploy.POLYGON;
        return names;
    }

    function expectedBytecodeHash(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        pure
        override
        returns (bytes32)
    {
        return LibRainDeployCloneMechanism.expectedBytecodeHash(suite, chainId);
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        RegistryBeaconProxyParams memory params = storedParams();
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, networks());
        LibRainDeployCloneMechanism.extend(d);
        DeployDependency[] memory externals = new DeployDependency[](2);
        externals[0] = LibExternalDeployments.deployedNow(params.factory);
        externals[1] = LibExternalDeployments.deployedNow(params.registry);
        LibExternalDeployments.add(d, externals);
        DeployCandidate[] memory candidates = new DeployCandidate[](1);
        candidates[0] = abi.decode(sCandidateData, (DeployCandidate));
        LibRainDeployDeclaration.addCandidates(d, candidates);
        return d;
    }

    /// A factory and registry, and a beacon per network: an `UpgradeableBeacon` on Arbitrum One, a
    /// `MockOwnable2StepBeacon` on Base and an `UpgradeableBeacon` under another owner on Polygon.
    function setUp() external {
        RegistryBeaconProxyParams memory params = LibRegistryBeaconProxyTest.live(
            vm, address(new MockCloneableV2()), address(this), hex"deadbeef", bytes32(uint256(5))
        );
        address[3] memory beacons = [
            params.beaconPerNetwork[0].beacon,
            address(new MockOwnable2StepBeacon(address(new MockCloneableV2()), address(this))),
            address(new UpgradeableBeacon(address(new MockCloneableV2()), address(0xB0B)))
        ];
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks());
        params.beaconPerNetwork = new RegistryBeaconOnNetwork[](3);
        for (uint256 i = 0; i < 3; i++) {
            params.beaconPerNetwork[i] =
                LibRegistryBeaconProxyTest.onNetwork(vm, params, configs[i].chainId, beacons[i]);
        }
        sParamsData = abi.encode(params);
        DeployCandidate memory candidate = LibRainDeployCloneMechanism.registryBeaconProxyCandidate(
            LibRegistryBeaconProxyTest.declared(
                PROXY_CANDIDATE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params)
            )
        );
        candidate.snapshot.networks = networks();
        sCandidateData = abi.encode(candidate);
    }

    /// `params` declared over the three networks, its runtime code generated on the first listed chain.
    function proxySuite(RegistryBeaconProxyParams memory params) internal returns (DeploySuite memory) {
        DeploySuite memory suite =
        LibRainDeployCloneMechanism.registryBeaconProxyCandidate(
            LibRegistryBeaconProxyTest.declared(PROXY_SUITE, params, LibRegistryBeaconProxyTest.runtimeOf(vm, params))
        )
        .snapshot;
        suite.networks = networks();
        return suite;
    }

    /// `params`'s proxy code on `chainId`, its beacon there serving the implementation it serves now.
    function codeOn(RegistryBeaconProxyParams memory params, uint256 chainId) internal returns (bytes memory) {
        address implementation = UpgradeableBeacon(
                LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, chainId).beacon
            ).implementation();
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCodeOnNetwork(
            vm, params, chainId, implementation, implementation.code
        );
    }

    function externalDeriveDeployment(DeploySuite memory suite) external returns (DerivedDeploy memory) {
        return deriveDeployment(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function externalCheckInternallyConsistent(DeploySuite memory suite) external {
        checkInternallyConsistent(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    /// Each chain derives the one address and the code its own beacon gives the proxy, the three codes distinct.
    function testDerivationGivesEachChainItsOwnBeaconsCode() external {
        RegistryBeaconProxyParams memory params = storedParams();
        DeploySuite memory suite = proxySuite(params);
        DerivedDeploy memory derived = this.externalDeriveDeployment(suite);
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks());
        assertEq(derived.chainIds.length, 3);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(derived.chainIds[i], configs[i].chainId, configs[i].name);
            assertEq(derived.deployedAddresses[i], suite.storedDeployedAddress, configs[i].name);
            assertEq(derived.bytecodeHashes[i], keccak256(codeOn(params, configs[i].chainId)), configs[i].name);
        }
        assertNotEq(derived.bytecodeHashes[0], derived.bytecodeHashes[1]);
        assertNotEq(derived.bytecodeHashes[1], derived.bytecodeHashes[2]);
        assertNotEq(derived.bytecodeHashes[0], derived.bytecodeHashes[2]);
    }

    /// One beacon listed for every chain derives the same code on each, the code the suite records.
    function testDerivationWithOneBeaconListedPerChainGivesEachChainTheRecordedCode() external {
        RegistryBeaconProxyParams memory params = storedParams();
        address beacon = params.beaconPerNetwork[0].beacon;
        for (uint256 i = 0; i < 3; i++) {
            params.beaconPerNetwork[i] =
                LibRegistryBeaconProxyTest.onNetwork(vm, params, params.beaconPerNetwork[i].chainId, beacon);
        }
        DeploySuite memory suite = proxySuite(params);
        DerivedDeploy memory derived = this.externalDeriveDeployment(suite);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(derived.deployedAddresses[i], suite.storedDeployedAddress);
            assertEq(derived.bytecodeHashes[i], suite.storedBytecodeHash);
        }
    }

    /// A suite listing one beacon for every chain is internally consistent, as a single-beacon suite always was.
    function testOneBeaconListedPerChainIsInternallyConsistent() external {
        RegistryBeaconProxyParams memory params = storedParams();
        address beacon = params.beaconPerNetwork[0].beacon;
        for (uint256 i = 0; i < 3; i++) {
            params.beaconPerNetwork[i] =
                LibRegistryBeaconProxyTest.onNetwork(vm, params, params.beaconPerNetwork[i].chainId, beacon);
        }
        this.externalCheckInternallyConsistent(proxySuite(params));
    }

    /// A suite whose chains each have their own beacon is internally consistent: each chain's derived code is checked
    /// against the code that chain's beacon gives the proxy, not against one chain's.
    function testEachChainOnItsOwnBeaconIsInternallyConsistent() external {
        this.externalCheckInternallyConsistent(proxySuite(storedParams()));
    }

    /// A chain the suite's networks name but its beacon list does not is refused while deriving.
    function testDerivationRefusesANetworkWithNoBeaconListed() external {
        RegistryBeaconProxyParams memory params = storedParams();
        RegistryBeaconOnNetwork[] memory two = new RegistryBeaconOnNetwork[](2);
        two[0] = params.beaconPerNetwork[0];
        two[1] = params.beaconPerNetwork[2];
        params.beaconPerNetwork = two;
        DeploySuite memory suite = proxySuite(params);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeployRegistryBeaconProxy.RegistryBeaconProxyNoBeaconOnNetwork.selector, uint256(8453)
            )
        );
        this.externalDeriveDeployment(suite);
    }
}
