// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    DeployDeclaration,
    DeploySuite,
    ExternalDeployment
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {
    RainDeployDeclarationChecks,
    UndeclaredDependency
} from "rain-deploy-0.1.60/src/abstract/RainDeployDeclarationChecks.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.60/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.60/src/lib/LibRainDeployZoltuMechanism.sol";
import {CloneDeploy, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {LibRainDeployCloneMechanism} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    exampleCloneDependencies,
    exampleCloneFactory,
    exampleCloneImplementation,
    exampleCloneNetworkDependencies
} from "../../abstract/ExampleCloneDeploys.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockCloneable} from "../../concrete/MockCloneable.sol";
import {LibNetworkDependencies} from "../../lib/LibNetworkDependencies.sol";
import {LibLazyBytes} from "rain-deploy-0.1.60/src/lib/LibLazyBytes.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";

/// @title RainDeployVerifyDeclarationCloneTest
/// @notice The declaration checks over a clone release whose factory is reached only through its mechanism data.
contract RainDeployVerifyDeclarationCloneTest is RainDeployDeclarationChecks {
    /// Whether the clone release declares only its implementation.
    bool internal sUndeclaredMechanismDependency;

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployCloneMechanism.extend(d);
        DeploySuite[] memory released = new DeploySuite[](1);
        released[0] = LibRainDeployCloneMechanism.cloneSuite(
            CloneDeploy({
                suite: "mock-clone",
                factory: exampleCloneFactory(),
                implementation: exampleCloneImplementation(),
                data: "",
                initDataPerNetwork: false,
                initData: LibRainDeployClone.noInitDataPerNetwork,
                salt: bytes32(uint256(1)),
                dependencies: exampleCloneNetworkDependencies()
            }),
            new uint256[](0)
        );
        if (sUndeclaredMechanismDependency) {
            released[0].dependencies = LibLazyBytes.inlined(
                LibNetworkDependencies.without(released[0].dependencies.get(), exampleCloneFactory())
            );
        }
        LibRainDeployDeclaration.addReleased(d, released);
        d.externalDeployments = new ExternalDeployment[](2);
        d.externalDeployments[0] =
            LibExternalDeployments.at(exampleCloneImplementation(), type(MockCloneable).runtimeCode);
        d.externalDeployments[1] = LibExternalDeployments.at(exampleCloneFactory(), type(MockCloneFactory).runtimeCode);
        return d;
    }

    function externalCheckDependenciesAreTheEmbeddedDeployments() external view {
        checkEmbeddedDeploymentsAreDependencies(declaration());
    }

    function testUndeclaredDependencyInMechanismData() external {
        sUndeclaredMechanismDependency = true;
        vm.expectRevert(abi.encodeWithSelector(UndeclaredDependency.selector, "mock-clone", exampleCloneFactory()));
        this.externalCheckDependenciesAreTheEmbeddedDeployments();
    }
}
