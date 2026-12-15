// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {LibRainDeployCloneMechanism} from "../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    DeployDeclaration,
    DeploySuite,
    ExternalDeployment,
    RainDeploySuitesBase
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {
    LazyBytes,
    LazyDependencies,
    LazyKeyOutOfRange,
    LibLazyBytes
} from "rain-deploy-0.1.61/src/lib/LibLazyBytes.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.61/src/lib/LibRainDeployZoltuMechanism.sol";
import {LibCloneReleases} from "../lib/LibCloneReleases.sol";
import {CLONE_ARTIFACT_PATH, CloneDeploy, LibRainDeployClone} from "../../src/lib/LibRainDeployClone.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {MockCloneFactory} from "../concrete/MockCloneFactory.sol";
import {MockCloneable} from "../concrete/MockCloneable.sol";
import {LibExternalDeployments} from "../lib/LibExternalDeployments.sol";
import {
    BYTECODE_HASH as EXAMPLE_CLONE_BYTECODE_HASH,
    CREATION_CODE as EXAMPLE_CLONE_CREATION_CODE,
    DEPENDENCY_HASHES as EXAMPLE_CLONE_DEPENDENCIES,
    DEPLOYED_ADDRESS as EXAMPLE_CLONE_DEPLOYED_ADDRESS,
    MECHANISM_DATA as EXAMPLE_CLONE_MECHANISM_DATA,
    RUNTIME_CODE as EXAMPLE_CLONE_RUNTIME_CODE
} from "../fixture-clone-record/0_0_1/ExampleClone.sol";

/// The address the Zoltu factory derives for `MockCloneFactory`, which is where a test puts it.
/// @return The factory's deterministic address.
function exampleCloneFactory() pure returns (address) {
    return LibRainDeploy.zoltuAddress(type(MockCloneFactory).creationCode);
}

/// The address the Zoltu factory derives for `MockCloneable`, the implementation the example clones
/// delegate into.
/// @return The implementation's deterministic address.
function exampleCloneImplementation() pure returns (address) {
    return LibRainDeploy.zoltuAddress(type(MockCloneable).creationCode);
}

/// The factory and the implementation every example clone is made from, with the runtime code each MUST hold.
/// @return The factory, then the implementation.
function exampleCloneExternalDeployments() pure returns (ExternalDeployment[] memory) {
    ExternalDeployment[] memory deployments = new ExternalDeployment[](2);
    deployments[0] = LibExternalDeployments.at(exampleCloneFactory(), type(MockCloneFactory).runtimeCode);
    deployments[1] = LibExternalDeployments.at(exampleCloneImplementation(), type(MockCloneable).runtimeCode);
    return deployments;
}

/// `exampleCloneExternalDeployments` as dependencies.
/// @return The factory, then the implementation.
function exampleCloneDependencies() pure returns (DeployDependency[] memory) {
    return LibExternalDeployments.dependencies(exampleCloneExternalDeployments());
}

/// `exampleCloneDependencies` on every supported network.
function exampleCloneNetworkDependencies() pure returns (NetworkDependency[] memory) {
    return LibRainDeploy.onNetworks(exampleCloneDependencies(), LibRainDeploy.supportedNetworks());
}

string constant EXAMPLE_CLONE_RECORD_ROOT = "test/fixture-clone-record";

string constant EXAMPLE_CLONE_RELEASE_TAG = "0_0_1";

string constant EXAMPLE_CLONE_RECORD_CONTRACT = "ExampleClone";

/// The declaration the committed release record of `example-clone` was written from.
/// @return The release's clone declaration.
function exampleCloneRelease() pure returns (CloneDeploy memory) {
    return CloneDeploy({
        suite: "example-clone@0_0_1",
        factory: exampleCloneFactory(),
        implementation: exampleCloneImplementation(),
        data: "",
        initDataPerNetwork: false,
        initData: LibRainDeployClone.noInitDataPerNetwork,
        salt: bytes32(uint256(3)),
        dependencies: exampleCloneNetworkDependencies()
    });
}

/// @return The example clone's committed release.
function exampleCloneReleased() pure returns (DeploySuite[] memory) {
    DeploySuite[] memory suites = new DeploySuite[](1);
    suites[0] = DeploySuite({
        suite: "example-clone@0_0_1",
        creationCode: LazyBytes(exampleCloneReleasedCreationCode, 0),
        storedDeployedAddress: EXAMPLE_CLONE_DEPLOYED_ADDRESS,
        storedBytecodeHash: EXAMPLE_CLONE_BYTECODE_HASH,
        storedRuntimeCode: LazyBytes(exampleCloneReleasedRuntimeCode, 0),
        artifactPath: CLONE_ARTIFACT_PATH,
        dependencies: LazyDependencies(exampleCloneReleasedDependencies, 0),
        mechanismData: LazyBytes(exampleCloneReleasedMechanismData, 0),
        networks: new string[](0),
        describedByMeta: LibLazyBytes.empty()
    });
    return suites;
}

/// @return The example clones released under their own keys.
function exampleCloneDeploys() pure returns (CloneDeploy[] memory) {
    CloneDeploy[] memory clones = new CloneDeploy[](2);
    clones[0] = CloneDeploy({
        suite: "example-clone",
        factory: exampleCloneFactory(),
        implementation: exampleCloneImplementation(),
        data: "",
        initDataPerNetwork: false,
        initData: LibRainDeployClone.noInitDataPerNetwork,
        salt: bytes32(uint256(1)),
        dependencies: exampleCloneNetworkDependencies()
    });
    clones[1] = CloneDeploy({
        suite: "example-clone-second-salt",
        factory: exampleCloneFactory(),
        implementation: exampleCloneImplementation(),
        data: hex"abcd",
        initDataPerNetwork: false,
        initData: LibRainDeployClone.noInitDataPerNetwork,
        salt: bytes32(uint256(2)),
        dependencies: exampleCloneNetworkDependencies()
    });
    return clones;
}

function addExampleClone(DeployDeclaration memory d) view {
    LibRainDeployDeclaration.addReleased(d, exampleCloneReleased());
    LibCloneReleases.addClones(d, exampleCloneDeploys());
}

/// @title ExampleCloneDeploys
/// @notice A clone deploy repo's declaration: the core, Zoltu and clone layers, then the example clones.
abstract contract ExampleCloneDeploys is RainDeploySuitesBase {
    function declaration() internal view virtual override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployCloneMechanism.extend(d);
        LibExternalDeployments.add(d, exampleCloneExternalDeployments());
        addExampleClone(d);
        return d;
    }
}

function exampleCloneReleasedCreationCode(uint256 i) pure returns (bytes memory) {
    if (i == 0) return EXAMPLE_CLONE_CREATION_CODE;
    revert LazyKeyOutOfRange(i);
}

function exampleCloneReleasedRuntimeCode(uint256 i) pure returns (bytes memory) {
    if (i == 0) return EXAMPLE_CLONE_RUNTIME_CODE;
    revert LazyKeyOutOfRange(i);
}

function exampleCloneReleasedDependencies(uint256 i) pure returns (NetworkDependency[] memory) {
    if (i == 0) return LibRainDeploy.decodedDependencyHashes(EXAMPLE_CLONE_DEPENDENCIES);
    revert LazyKeyOutOfRange(i);
}

function exampleCloneReleasedMechanismData(uint256 i) pure returns (bytes memory) {
    if (i == 0) return EXAMPLE_CLONE_MECHANISM_DATA;
    revert LazyKeyOutOfRange(i);
}
