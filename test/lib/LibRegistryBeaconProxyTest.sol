// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {ConfigRegistry} from "rain-deploy-0.1.44/src/concrete/ConfigRegistry.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.44/src/interface/IConfigRegistryV5.sol";
import {DeployDependency} from "rain-deploy-0.1.44/src/lib/LibRainDeploy.sol";
import {TestCloneFactory} from "../../src/test/TestCloneFactory.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyDeploy,
    RegistryBeaconProxyParams
} from "../../src/lib/LibRainDeployRegistryBeaconProxy.sol";

/// @title LibRegistryBeaconProxyTest
/// @notice The registry beacon proxy declarations the tests share.
library LibRegistryBeaconProxyTest {
    address internal constant AUTHORITY =
        address(uint160(uint256(keccak256("rain.factory.test.registry-beacon-proxy.authority"))));
    bytes32 internal constant BEACON_NAME = keccak256("rain.factory.test.registry-beacon-proxy.beacon");

    /// Binds `BEACON_NAME` under `AUTHORITY` in `registry` to `beacon`.
    /// @param vm The Vm instance to prank with.
    /// @param registry A `ConfigRegistry`.
    /// @param beacon The beacon.
    function bind(Vm vm, address registry, address beacon) internal {
        vm.prank(AUTHORITY);
        IConfigRegistryV5(registry).registerV5(AUTHORITY, BEACON_NAME, "address", abi.encode(beacon), "");
    }

    /// A fresh `TestCloneFactory`, `ConfigRegistry` and `UpgradeableBeacon` serving `implementation`, the beacon
    /// bound in the registry and listed for the current chain.
    /// @param vm The Vm instance to prank with.
    /// @param implementation The implementation the beacon serves.
    /// @param beaconOwner The beacon's owner.
    /// @param data The init data.
    /// @param salt The salt.
    /// @return The factory call.
    function live(Vm vm, address implementation, address beaconOwner, bytes memory data, bytes32 salt)
        internal
        returns (RegistryBeaconProxyParams memory)
    {
        address registry = address(new ConfigRegistry());
        address beacon = address(new UpgradeableBeacon(implementation, beaconOwner));
        bind(vm, registry, beacon);
        RegistryBeaconProxyParams memory params = RegistryBeaconProxyParams({
            factory: address(new TestCloneFactory()),
            registry: registry,
            authority: AUTHORITY,
            beaconName: BEACON_NAME,
            beaconPerNetwork: new RegistryBeaconOnNetwork[](0),
            data: data,
            salt: salt,
            implementation: implementation,
            implementationRuntimeCode: implementation.code
        });
        params.beaconPerNetwork = onlyOn(vm, params, block.chainid, beacon);
        return params;
    }

    /// `entry` with the runtime code `params`'s proxy has with the name bound to the entry's beacon, simulated with
    /// that beacon serving `params.implementation`, and that code's hash.
    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param entry The entry.
    /// @return `entry` with its proxy code.
    function withProxyCode(Vm vm, RegistryBeaconProxyParams memory params, RegistryBeaconOnNetwork memory entry)
        internal
        returns (RegistryBeaconOnNetwork memory)
    {
        bytes memory proxyRuntimeCode = LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
            vm, params, entry.beacon, params.implementation, params.implementationRuntimeCode
        );
        return RegistryBeaconOnNetwork({
            chainId: entry.chainId,
            beacon: entry.beacon,
            codeHash: entry.codeHash,
            proxyCodeHash: keccak256(proxyRuntimeCode),
            proxyRuntimeCode: proxyRuntimeCode
        });
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainId The chain id.
    /// @param beacon The beacon.
    /// @return `beacon` on `chainId`, at the hash of the code it holds now, with `params`'s proxy code there.
    function onNetwork(Vm vm, RegistryBeaconProxyParams memory params, uint256 chainId, address beacon)
        internal
        returns (RegistryBeaconOnNetwork memory)
    {
        return withProxyCode(
            vm,
            params,
            RegistryBeaconOnNetwork({
                chainId: chainId,
                beacon: beacon,
                codeHash: beacon.codehash,
                proxyCodeHash: bytes32(0),
                proxyRuntimeCode: ""
            })
        );
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainId The chain id.
    /// @param beacon The beacon.
    /// @return `onNetwork(vm, params, chainId, beacon)` alone.
    function onlyOn(Vm vm, RegistryBeaconProxyParams memory params, uint256 chainId, address beacon)
        internal
        returns (RegistryBeaconOnNetwork[] memory)
    {
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = new RegistryBeaconOnNetwork[](1);
        beaconPerNetwork[0] = onNetwork(vm, params, chainId, beacon);
        return beaconPerNetwork;
    }

    /// @param vm The Vm instance to simulate with.
    /// @param params The factory call.
    /// @param chainIds The chain ids.
    /// @param beacon The beacon.
    /// @return `params.beaconPerNetwork` then `onNetwork(vm, params, chainId, beacon)` for each of `chainIds`.
    function alsoOn(Vm vm, RegistryBeaconProxyParams memory params, uint256[] memory chainIds, address beacon)
        internal
        returns (RegistryBeaconOnNetwork[] memory)
    {
        uint256 listed = params.beaconPerNetwork.length;
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = new RegistryBeaconOnNetwork[](listed + chainIds.length);
        for (uint256 i = 0; i < listed; i++) {
            beaconPerNetwork[i] = params.beaconPerNetwork[i];
        }
        for (uint256 i = 0; i < chainIds.length; i++) {
            beaconPerNetwork[listed + i] = onNetwork(vm, params, chainIds[i], beacon);
        }
        return beaconPerNetwork;
    }

    /// `params` declared, its factory and registry its dependencies with the code they hold now.
    /// @param suite The suite key.
    /// @param params The factory call.
    /// @param runtimeCode The proxy's declared runtime code.
    /// @return The declaration.
    function declared(string memory suite, RegistryBeaconProxyParams memory params, bytes memory runtimeCode)
        internal
        view
        returns (RegistryBeaconProxyDeploy memory)
    {
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = DeployDependency({deployedAddress: params.factory, runtimeCode: params.factory.code});
        dependencies[1] = DeployDependency({deployedAddress: params.registry, runtimeCode: params.registry.code});
        return RegistryBeaconProxyDeploy({
            suite: suite,
            factory: params.factory,
            registry: params.registry,
            authority: params.authority,
            beaconName: params.beaconName,
            beaconPerNetwork: params.beaconPerNetwork,
            data: params.data,
            salt: params.salt,
            dependencies: dependencies,
            runtimeCode: runtimeCode,
            implementation: params.implementation,
            implementationRuntimeCode: params.implementationRuntimeCode
        });
    }

    /// The generated runtime code of `params`'s proxy on the chain of `params.beaconPerNetwork[0]`, its beacon
    /// serving the implementation the real beacon there serves.
    /// @param vm The Vm instance to generate with.
    /// @param params The factory call, a real beacon at its `beaconPerNetwork[0]`.
    /// @return The proxy's runtime code.
    function runtimeOf(Vm vm, RegistryBeaconProxyParams memory params) internal returns (bytes memory) {
        address implementation = UpgradeableBeacon(params.beaconPerNetwork[0].beacon).implementation();
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCodeOnNetwork(
            vm, params, params.beaconPerNetwork[0].chainId, implementation, implementation.code
        );
    }
}
