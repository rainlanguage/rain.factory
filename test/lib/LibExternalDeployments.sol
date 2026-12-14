// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {
    DeployDeclaration,
    DeployDependency,
    ExternalDeployment
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";
import {NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {EncodableExternalDeployment, LibEncodableDeploySuite} from "./LibEncodableDeploySuite.sol";

/// A test looked up an external deployment its declaration does not declare.
/// @param deployedAddress The address.
error ExternalDeploymentUndeclared(address deployedAddress);

/// @title LibExternalDeployments
/// @notice Declares deployments outside a fixture's suites as its external deployments.
library LibExternalDeployments {
    /// Appends each of `deployments` to `d.externalDeployments`.
    /// @param d The declaration, mutated.
    /// @param deployments The deployments.
    function add(DeployDeclaration memory d, ExternalDeployment[] memory deployments) internal pure {
        ExternalDeployment[] memory externals =
            new ExternalDeployment[](d.externalDeployments.length + deployments.length);
        for (uint256 i = 0; i < d.externalDeployments.length; i++) {
            externals[i] = d.externalDeployments[i];
        }
        for (uint256 i = 0; i < deployments.length; i++) {
            externals[d.externalDeployments.length + i] = deployments[i];
        }
        d.externalDeployments = externals;
    }

    /// @param deployedAddress The address.
    /// @param runtimeCode The code it holds.
    /// @return The deployment of `runtimeCode` at `deployedAddress`.
    function at(address deployedAddress, bytes memory runtimeCode) internal pure returns (ExternalDeployment memory) {
        return ExternalDeployment({
            deployedAddress: deployedAddress,
            codeHash: keccak256(runtimeCode),
            runtimeCode: LibLazyBytes.inlined(runtimeCode)
        });
    }

    /// @param deployments The deployments.
    /// @return Each of `deployments` as a dependency on its code hash.
    function dependencies(ExternalDeployment[] memory deployments) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory out = new DeployDependency[](deployments.length);
        for (uint256 i = 0; i < deployments.length; i++) {
            out[i] =
                DeployDependency({deployedAddress: deployments[i].deployedAddress, codeHash: deployments[i].codeHash});
        }
        return out;
    }

    /// Etches each of `required` with the code `d` declares at its address, persistent across forks.
    /// @param vm The cheatcodes.
    /// @param d The declaration.
    /// @param required The dependencies.
    function etch(Vm vm, DeployDeclaration memory d, NetworkDependency[] memory required) internal {
        for (uint256 i = 0; i < required.length; i++) {
            address deployedAddress = required[i].dependency.deployedAddress;
            vm.etch(deployedAddress, codeAt(d, deployedAddress));
            vm.makePersistent(deployedAddress);
        }
    }

    /// @param d The declaration.
    /// @param deployedAddress An address `d` declares an external deployment at.
    /// @return The code it declares there.
    function codeAt(DeployDeclaration memory d, address deployedAddress) internal view returns (bytes memory) {
        for (uint256 i = 0; i < d.externalDeployments.length; i++) {
            if (d.externalDeployments[i].deployedAddress == deployedAddress) {
                return d.externalDeployments[i].runtimeCode.get();
            }
        }
        revert ExternalDeploymentUndeclared(deployedAddress);
    }

    /// Appends each of `deployments` to `d.externalDeployments`.
    /// @param d The declaration, mutated.
    /// @param deployments The deployments.
    function add(DeployDeclaration memory d, EncodableExternalDeployment[] memory deployments) internal pure {
        add(d, LibEncodableDeploySuite.lazy(deployments));
    }

    /// @param deployedAddress The address.
    /// @param runtimeCode The code it holds.
    /// @return The deployment of `runtimeCode` at `deployedAddress`, storable and crossing an external call.
    function encodableAt(address deployedAddress, bytes memory runtimeCode)
        internal
        pure
        returns (EncodableExternalDeployment memory)
    {
        return EncodableExternalDeployment({
            deployedAddress: deployedAddress, codeHash: keccak256(runtimeCode), runtimeCode: runtimeCode
        });
    }

    /// @param deployed An address.
    /// @return `deployed` with the code it holds now.
    function deployedNow(address deployed) internal view returns (EncodableExternalDeployment memory) {
        return encodableAt(deployed, deployed.code);
    }
}
