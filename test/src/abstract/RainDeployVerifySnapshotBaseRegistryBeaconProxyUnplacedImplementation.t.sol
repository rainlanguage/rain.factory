// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";

import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment,
    UnknownDependency
} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifySnapshotBase} from "rain-deploy-0.1.62/src/abstract/RainDeployVerifySnapshotBase.sol";
import {DerivedDeploy, LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    RegistryBeaconProxyDeploy,
    RegistryBeaconProxyParams
} from "../../../src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {MockCloneableV2} from "../../concrete/MockCloneableV2.sol";
import {LibRegistryBeaconProxyTest} from "../../lib/LibRegistryBeaconProxyTest.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title RainDeployVerifySnapshotBaseRegistryBeaconProxyUnplacedImplementationTest
/// @notice A registry beacon proxy whose dependencies are its factory and registry alone derives with the implementation
/// its beacon serves placed from the declaration.
contract RainDeployVerifySnapshotBaseRegistryBeaconProxyUnplacedImplementationTest is RainDeployVerifySnapshotBase {
    string constant PROXY_SUITE = "registry-beacon-proxy@0_0_1";

    address constant IMPLEMENTATION = address(uint160(uint256(keccak256("rain.factory.test.unplaced.implementation"))));

    bytes internal sParamsData;
    bytes internal sReleasedData;
    bytes internal sProxyCode;
    bytes internal sImplementationCode;
    bool internal sDeclareImplementation;

    function networks() internal pure returns (string[] memory) {
        string[] memory names = new string[](1);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        return names;
    }

    function expectedBytecodeHash(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override
        returns (bytes32)
    {
        return LibRainDeployCloneMechanism.expectedBytecodeHash(suite, chainId);
    }

    function factoryAndRegistry(RegistryBeaconProxyParams memory params)
        internal
        view
        returns (ExternalDeployment[] memory)
    {
        ExternalDeployment[] memory deployments = new ExternalDeployment[](2);
        deployments[0] = LibExternalDeployments.at(params.factory, params.factory.code);
        deployments[1] = LibExternalDeployments.at(params.registry, params.registry.code);
        return deployments;
    }

    function declaration() internal view override returns (DeployDeclaration memory) {
        RegistryBeaconProxyParams memory params = abi.decode(sParamsData, (RegistryBeaconProxyParams));
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, networks());
        LibRainDeployCloneMechanism.extend(d);
        LibExternalDeployments.add(d, factoryAndRegistry(params));
        if (sDeclareImplementation) {
            ExternalDeployment[] memory implementation = new ExternalDeployment[](1);
            implementation[0] = LibExternalDeployments.at(IMPLEMENTATION, sImplementationCode);
            LibExternalDeployments.add(d, implementation);
        }
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = abi.decode(sReleasedData, (EncodableDeploySuite)).lazy();
        LibRainDeployDeclaration.addReleased(d, released);
        return d;
    }

    /// A live beacon on Arbitrum One serving a live implementation, the entry naming `IMPLEMENTATION` instead: an
    /// address with no code, declared external with the live implementation's code.
    function setUp() external {
        address live = address(new MockCloneableV2());
        RegistryBeaconProxyParams memory params =
            LibRegistryBeaconProxyTest.live(vm, live, address(this), hex"deadbeef", bytes32(uint256(5)));
        params.beaconPerNetwork =
            LibRegistryBeaconProxyTest.onlyOn(vm, params, 42161, params.beaconPerNetwork[0].beacon);
        sProxyCode = LibRegistryBeaconProxyTest.runtimeOf(vm, params);
        params.beaconPerNetwork[0].implementation = IMPLEMENTATION;
        sImplementationCode = live.code;
        sDeclareImplementation = true;
        sParamsData = abi.encode(params);
        DeploySuite memory released = LibRainDeployCloneMechanism.registryBeaconProxySuite(
            RegistryBeaconProxyDeploy({
                suite: PROXY_SUITE,
                factory: params.factory,
                registry: params.registry,
                authority: params.authority,
                beaconName: params.beaconName,
                beaconPerNetwork: params.beaconPerNetwork,
                data: params.data,
                salt: params.salt,
                dependencies: LibRainDeploy.onNetworks(
                    LibExternalDeployments.dependencies(factoryAndRegistry(params)), networks()
                ),
                runtimeCode: sProxyCode
            })
        );
        released.networks = networks();
        sReleasedData = abi.encode(LibEncodableDeploySuite.encodable(released));
    }

    function released() internal view returns (EncodableDeploySuite memory) {
        return abi.decode(sReleasedData, (EncodableDeploySuite));
    }

    function externalDeriveDeployment(EncodableDeploySuite memory suiteEncoded)
        external
        returns (DerivedDeploy memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return deriveDeployment(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function externalCheckInternallyConsistent(EncodableDeploySuite memory suiteEncoded) external {
        DeploySuite memory suite = suiteEncoded.lazy();
        checkInternallyConsistent(declaration(), LibRainDeployDeclaration.emptyIndex(), suite);
    }

    function testDerivationPlacesTheImplementationTheBeaconServesThoughNoDependencyNamesIt() external {
        assertEq(IMPLEMENTATION.code.length, 0);
        DeploySuite memory suite = released().lazy();
        DerivedDeploy memory derived = this.externalDeriveDeployment(released());
        assertEq(derived.chainIds.length, 1);
        assertEq(derived.chainIds[0], 42161);
        assertEq(derived.deployedAddresses[0], suite.storedDeployedAddress);
        assertEq(derived.bytecodeHashes[0], keccak256(sProxyCode));
        assertEq(IMPLEMENTATION.code.length, 0);
    }

    function testTheSuiteIsInternallyConsistentThoughNoDependencyNamesTheImplementation() external {
        this.externalCheckInternallyConsistent(released());
    }

    function testDerivationRefusesAnImplementationTheDeclarationDoesNotPlace() external {
        sDeclareImplementation = false;
        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, PROXY_SUITE, IMPLEMENTATION));
        this.externalDeriveDeployment(released());
    }
}
