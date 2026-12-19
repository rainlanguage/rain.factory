// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "rain-deploy-0.1.62/src/lib/LibLazyBytes.sol";

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment,
    RainDeploySuitesBase,
    SnapshotFile
} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {RAIN_COPYRIGHT_TEXT, RAIN_SPDX_LICENSE_IDENTIFIER} from "rain-sol-codegen-0.1.39/src/lib/LibCodeGen.sol";
import {LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {DeploySuiteIndex, LibRainDeployDeclaration} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";
import {
    DEPENDENCY_HASHES_DECLARATION,
    LibRainDeploySnapshot
} from "rain-deploy-0.1.62/src/lib/LibRainDeploySnapshot.sol";
import {
    FrozenSnapshotMechanismDataMissing,
    LibRainDeploySnapshot
} from "rain-deploy-0.1.62/src/lib/LibRainDeploySnapshot.sol";
import {CLONE_ARTIFACT_PATH, CloneNetworks, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {
    CLONE_PER_NETWORK_MECHANISM,
    LibRainDeployCloneMechanism
} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployCloneSnapshot,
    SnapshotNothingDeployed,
    SnapshotStateRevertFailed
} from "../../../src/lib/LibRainDeployCloneSnapshot.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockSnapshotDeletingCloneable} from "../../concrete/MockSnapshotDeletingCloneable.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";
import {LibSuiteIndexPointers} from "../../lib/LibSuiteIndexPointers.sol";
import {DEPENDENCY_HASHES as EXAMPLE_CLONE_DEPENDENCIES} from "../../fixture-clone-record/0_0_1/ExampleClone.sol";
import {
    EXAMPLE_CLONE_RECORD_CONTRACT,
    EXAMPLE_CLONE_RECORD_ROOT,
    EXAMPLE_CLONE_RELEASE_TAG,
    exampleCloneRelease
} from "../../abstract/ExampleCloneDeploys.sol";
import {
    PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID,
    PER_NETWORK_CLONE_POLYGON_CHAIN_ID,
    PER_NETWORK_CLONE_RECORD_CONTRACT,
    PER_NETWORK_CLONE_RECORD_ROOT,
    PER_NETWORK_CLONE_RELEASE_TAG,
    perNetworkClone,
    perNetworkCloneChainIds,
    perNetworkCloneLayers,
    perNetworkCloneRelease
} from "../../abstract/PerNetworkCloneDeploys.sol";

/// @title LibRainDeployCloneSnapshotTest
/// @notice The clone and per-network clone record writers, and the released lib a per-network clone record yields.
contract LibRainDeployCloneSnapshotTest is Test, RainDeploySuitesBase {
    using LibSuiteIndexPointers for DeploySuite[];
    using LibSuiteIndexPointers for address[][];

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d = perNetworkCloneLayers();
        ExternalDeployment[] memory implementation = new ExternalDeployment[](1);
        implementation[0] = snapshotDeletingImplementation();
        LibExternalDeployments.add(d, implementation);
        return d;
    }

    /// The roots the writer tests produce into, one per test so tests running in parallel never share one.
    string constant CLONE_RECORD_NO_RESIDUE_ROOT = "fixture-lib/snapshot-clone/clone-record-no-residue";
    string constant CLONE_RECORD_DEPLOY_NOT_CLAIMS_ROOT = "fixture-lib/snapshot-clone/clone-record-deploy-not-claims";
    string constant PER_NETWORK_RECORD_DEPLOY_NOT_CLAIMS_ROOT =
        "fixture-lib/snapshot-clone/per-network-record-deploy-not-claims";
    string constant RELEASED_PER_NETWORK_LIB_DIR = "fixture-lib/snapshot-clone/released-per-network";

    /// @param root The root to write under.
    /// @param tag The release tag.
    /// @param contractName The record's contract.
    /// @param suite The suite, its networks the declaration's.
    /// @return The path written.
    function writeRecord(string memory root, string memory tag, string memory contractName, DeploySuite memory suite)
        internal
        returns (string memory)
    {
        DeployDeclaration memory d = declaration();
        suite.networks = d.networks;
        return writeSuiteSnapshot(
            d,
            LibRainDeployDeclaration.emptyIndex(),
            vm,
            SnapshotFile(root, tag, contractName, RAIN_SPDX_LICENSE_IDENTIFIER, RAIN_COPYRIGHT_TEXT),
            suite
        );
    }

    /// @return The declaration suite of `exampleCloneRelease()`.
    function exampleCloneReleaseSuite() internal view returns (DeploySuite memory) {
        return LibRainDeployCloneMechanism.cloneSuite(exampleCloneRelease(), new uint256[](0));
    }

    /// The clone writer deploys locally only to read what it records, inside a state snapshot it
    /// reverts.
    function testCloneWriterLeavesNoDeployBehind() external {
        DeploySuite memory suite = exampleCloneReleaseSuite();
        assertEq(suite.storedDeployedAddress.code.length, 0);
        for (uint256 i = 0; i < suite.dependencies.get().length; i++) {
            assertEq(suite.dependencies.get()[i].dependency.deployedAddress.code.length, 0);
        }

        writeRecord(CLONE_RECORD_NO_RESIDUE_ROOT, EXAMPLE_CLONE_RELEASE_TAG, EXAMPLE_CLONE_RECORD_CONTRACT, suite);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(CLONE_RECORD_NO_RESIDUE_ROOT, true);

        assertEq(suite.storedDeployedAddress.code.length, 0);
        for (uint256 i = 0; i < suite.dependencies.get().length; i++) {
            assertEq(suite.dependencies.get()[i].dependency.deployedAddress.code.length, 0);
        }
    }

    /// The clone writer records what the mechanism deployed, not what the suite claims about it.
    function testCloneWriterRecordsTheDeployNotTheSuiteClaims() external {
        DeploySuite memory suite = exampleCloneReleaseSuite();
        suite.storedDeployedAddress = address(uint160(suite.storedDeployedAddress) + 1);
        suite.storedRuntimeCode = LibLazyBytes.inlined(hex"00");

        string memory written = writeRecord(
            CLONE_RECORD_DEPLOY_NOT_CLAIMS_ROOT, EXAMPLE_CLONE_RELEASE_TAG, EXAMPLE_CLONE_RECORD_CONTRACT, suite
        );
        string memory reproduced = vm.readFile(written);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(CLONE_RECORD_DEPLOY_NOT_CLAIMS_ROOT, true);

        assertEq(
            reproduced,
            vm.readFile(
                LibRainDeploySnapshot.pathForSnapshot(
                    EXAMPLE_CLONE_RECORD_ROOT, EXAMPLE_CLONE_RELEASE_TAG, EXAMPLE_CLONE_RECORD_CONTRACT
                )
            )
        );
    }

    string constant CLONE_RECORD_DEPENDENCIES_ROOT = "fixture-lib/snapshot-clone/clone-record-dependencies";

    /// The `DEPENDENCY_HASHES` a clone record emits decodes back to the suite's dependencies.
    function testCloneRecordDependencyHashesDecodeToTheSuiteDependencies() external {
        DeploySuite memory suite = exampleCloneReleaseSuite();
        string memory written = writeRecord(
            CLONE_RECORD_DEPENDENCIES_ROOT, EXAMPLE_CLONE_RELEASE_TAG, EXAMPLE_CLONE_RECORD_CONTRACT, suite
        );
        string memory record = vm.readFile(written);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(CLONE_RECORD_DEPENDENCIES_ROOT, true);

        string memory declared = vm.split(record, string.concat("\n", DEPENDENCY_HASHES_DECLARATION, "\n    hex\""))[1];
        bytes memory encoded = vm.parseBytes(string.concat("0x", vm.split(declared, "\"")[0]));

        NetworkDependency[] memory dependencies = suite.dependencies.get();
        assertGt(dependencies.length, 0);
        assertEq(abi.encode(LibRainDeploy.decodedDependencyHashes(encoded)), abi.encode(dependencies));
        assertEq(
            abi.encode(LibRainDeploy.decodedDependencyHashes(EXAMPLE_CLONE_DEPENDENCIES)), abi.encode(dependencies)
        );
    }

    /// The per-network writer records each network's address from the LOCAL deploy, not from the
    /// addresses the suite's `CloneNetworks` claims.
    function testPerNetworkCloneWriterRecordsTheDeployNotTheSuiteClaims() external {
        DeploySuite memory suite =
            LibRainDeployCloneMechanism.cloneSuite(perNetworkCloneRelease(), perNetworkCloneChainIds());
        CloneNetworks memory clones = LibRainDeployCloneMechanism.cloneNetworks(suite);
        assertEq(clones.networks.length, 2);
        assertEq(clones.networks[0].chainId, PER_NETWORK_CLONE_ARBITRUM_ONE_CHAIN_ID);
        assertEq(clones.networks[1].chainId, PER_NETWORK_CLONE_POLYGON_CHAIN_ID);
        assertTrue(clones.networks[0].deployedAddress != clones.networks[1].deployedAddress);
        (clones.networks[0].deployedAddress, clones.networks[1].deployedAddress) =
        (clones.networks[1].deployedAddress, clones.networks[0].deployedAddress);
        suite.mechanismData = LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, abi.encode(clones)));
        suite.storedRuntimeCode = LibLazyBytes.inlined(hex"00");

        string memory written = writeRecord(
            PER_NETWORK_RECORD_DEPLOY_NOT_CLAIMS_ROOT,
            PER_NETWORK_CLONE_RELEASE_TAG,
            PER_NETWORK_CLONE_RECORD_CONTRACT,
            suite
        );
        string memory reproduced = vm.readFile(written);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(PER_NETWORK_RECORD_DEPLOY_NOT_CLAIMS_ROOT, true);

        assertEq(reproduced, vm.readFile(perNetworkRecordPaths()[0]));
    }

    string constant SHARED_INDEX_ROOT = "fixture-lib/snapshot-clone/shared-index";

    /// The writer's local deploy reaches the clone's dependency closure through the caller's index, so writing several
    /// records over one index builds it once.
    function testCloneWriterBuildsTheCallersIndexOnce() external {
        DeployDeclaration memory d = declaration();
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        DeploySuite memory clone = exampleCloneReleaseSuite();
        clone.networks = d.networks;
        DeploySuite memory perNetwork =
            LibRainDeployCloneMechanism.cloneSuite(perNetworkCloneRelease(), perNetworkCloneChainIds());
        perNetwork.networks = d.networks;

        LibRainDeployCloneSnapshot.writeSuiteSnapshot(
            d,
            index,
            vm,
            SnapshotFile(SHARED_INDEX_ROOT, "0_0_1", "Clone", RAIN_SPDX_LICENSE_IDENTIFIER, RAIN_COPYRIGHT_TEXT),
            clone
        );
        assertTrue(index.built);
        uint256 builtSuites = index.suites.pointer();
        uint256 builtRecorded = index.recorded.pointer();

        LibRainDeployCloneSnapshot.writeSuiteSnapshot(
            d,
            index,
            vm,
            SnapshotFile(
                SHARED_INDEX_ROOT, "0_0_1", "PerNetworkClone", RAIN_SPDX_LICENSE_IDENTIFIER, RAIN_COPYRIGHT_TEXT
            ),
            perNetwork
        );
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(SHARED_INDEX_ROOT, true);

        assertEq(index.suites.pointer(), builtSuites);
        assertEq(index.recorded.pointer(), builtRecorded);
    }

    /// The import a per-network clone release contributes to its released lib.
    string constant EXPECTED_PER_NETWORK_IMPORT = "import {\n"
        "    BYTECODE_HASH as PerNetworkClone_0_0_1_BYTECODE_HASH,\n"
        "    CREATION_CODE as PerNetworkClone_0_0_1_CREATION_CODE,\n"
        "    RUNTIME_CODE as PerNetworkClone_0_0_1_RUNTIME_CODE,\n"
        "    DEPENDENCY_HASHES as PerNetworkClone_0_0_1_DEPENDENCY_HASHES,\n"
        "    MECHANISM_DATA as PerNetworkClone_0_0_1_MECHANISM_DATA\n" "} from \"./0_0_1/PerNetworkClone.sol\";\n\n";

    /// The entry a per-network clone release contributes.
    string constant EXPECTED_PER_NETWORK_ENTRY = "        suites[0] = DeploySuite({\n"
        "            suite: \"per-network-clone@0_0_1\",\n" "            creationCode: LazyBytes(creationCode, 0),\n"
        "            storedDeployedAddress: address(0),\n"
        "            storedBytecodeHash: PerNetworkClone_0_0_1_BYTECODE_HASH,\n"
        "            storedRuntimeCode: LazyBytes(runtimeCode, 0),\n"
        "            artifactPath: \"rain-factory/EIP1167Clone.sol:EIP1167Clone\",\n"
        "            dependencies: LazyDependencies(dependencies, 0),\n"
        "            mechanismData: LazyBytes(mechanismData, 0),\n" "            networks: networks,\n"
        "            describedByMeta: LibLazyBytes.empty()\n" "        });\n";

    /// The committed `per-network-clone` record's path, as `frozenSnapshotPaths` spells it.
    /// @return The one record file.
    function perNetworkRecordPaths() internal pure returns (string[] memory) {
        string[] memory paths = new string[](1);
        paths[0] = LibRainDeploySnapshot.pathForSnapshot(
            PER_NETWORK_CLONE_RECORD_ROOT, PER_NETWORK_CLONE_RELEASE_TAG, PER_NETWORK_CLONE_RECORD_CONTRACT
        );
        return paths;
    }

    /// The declaration the per-network released lib takes its metadata from.
    /// @return The `per-network-clone` declaration's suite.
    function perNetworkTemplate() internal view returns (DeploySuite memory) {
        return LibRainDeployCloneMechanism.cloneSuite(
            perNetworkClone("per-network-clone", bytes32(uint256(4))), perNetworkCloneChainIds()
        );
    }

    /// The header every generated file carries under the org's licence and copyright, followed by the blank line
    /// every writer puts after it. Split so `reuse lint` does not read it as this file's own licence declaration.
    /// @return The prefix.
    function generatedFilePrefix() internal pure returns (string memory) {
        return string.concat(
            "// SPDX-License",
            "-Identifier: ",
            RAIN_SPDX_LICENSE_IDENTIFIER,
            "\n",
            "// SPDX-FileCopyrightText: ",
            RAIN_COPYRIGHT_TEXT,
            "\n",
            "pragma solidity ^0.8.25;\n\n",
            "// THIS FILE IS AUTOGENERATED BY THE BUILD SCRIPT. DO NOT EDIT BY HAND.\n\n"
        );
    }

    /// A per-network clone release is imported without `DEPLOYED_ADDRESS` — the record declares
    /// none, so importing it would not compile — and with its `MECHANISM_DATA`.
    function testReleasedImportOfAPerNetworkCloneRelease() external view {
        string memory path = perNetworkRecordPaths()[0];
        assertEq(
            LibRainDeploySnapshot.releasedImport(
                vm, path, LibRainDeploySnapshot.recordedFacts(declaration(), vm, path)
            ),
            EXPECTED_PER_NETWORK_IMPORT
        );
    }

    /// A per-network clone release's entry stores no address and reads its fields through the lazy tables, the shape of
    /// `perNetworkCloneReleased()`.
    function testReleasedSuiteEntryOfAPerNetworkCloneRelease() external view {
        assertEq(
            LibRainDeploySnapshot.releasedSuiteEntry(
                vm, 0, perNetworkRecordPaths()[0], perNetworkTemplate(), declaration()
            ),
            EXPECTED_PER_NETWORK_ENTRY
        );
    }

    /// A generated lib reaches this package's source through the rain-factory version the manifest pins, as a bare
    /// version or a table's `version`, and through this repo's lib dir when nothing pins it.
    function testFactoryImportRootIsThePinnedRainFactoryVersion() external view {
        assertEq(
            LibRainDeployCloneSnapshot.factoryImportRootForToml(vm, "[dependencies]\nrain-factory = \"0.2.5\"\n"),
            "rain-factory-0.2.5/src/"
        );
        assertEq(
            LibRainDeployCloneSnapshot.factoryImportRootForToml(
                vm, "[dependencies]\nrain-factory = { version = \"0.2.6\", git = \"https://example.com\" }\n"
            ),
            "rain-factory-0.2.6/src/"
        );
        assertEq(
            LibRainDeployCloneSnapshot.factoryImportRootForToml(vm, "[dependencies]\nforge-std = \"1.17.0\"\n"), "../"
        );
    }

    /// The released lib written from the committed per-network record over a per-network clone
    /// template is the prefix, the suites and mechanism imports, the per-network import and the per-network entry.
    function testWriteReleasedSuitesLibOfAPerNetworkCloneRecord() external {
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.createDir(RELEASED_PER_NETWORK_LIB_DIR, true);

        string memory written = LibRainDeploySnapshot.writeReleasedSuitesLib(
            vm,
            RELEASED_PER_NETWORK_LIB_DIR,
            PER_NETWORK_CLONE_RECORD_ROOT,
            PER_NETWORK_CLONE_RECORD_CONTRACT,
            perNetworkTemplate(),
            declaration()
        );
        string memory emitted = vm.readFile(written);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(RELEASED_PER_NETWORK_LIB_DIR, true);

        assertEq(
            emitted,
            string.concat(
                generatedFilePrefix(),
                "import {\n    DeployDependency,\n    DeploySuite,\n    LazyBytes,\n    LazyDependencies,\n",
                "    LazyKeyOutOfRange,\n    LibLazyBytes,\n    LibRainDeploy,\n    NetworkDependency\n} from \"",
                LibRainDeploySnapshot.derivedSuitesImportPath(vm),
                "\";\n",
                "import {CLONE_PER_NETWORK_MECHANISM} from \"../lib/LibRainDeployCloneMechanism.sol\";\n\n",
                EXPECTED_PER_NETWORK_IMPORT,
                LibRainDeploySnapshot.releasedLibraryBlock(
                    vm,
                    "LibPerNetworkCloneReleased",
                    PER_NETWORK_CLONE_RECORD_CONTRACT,
                    perNetworkRecordPaths(),
                    perNetworkTemplate(),
                    declaration()
                )
            )
        );
        assertTrue(vm.contains(emitted, EXPECTED_PER_NETWORK_ENTRY));
        assertTrue(vm.contains(emitted, "        if (i == 0) return PerNetworkClone_0_0_1_CREATION_CODE;\n"));
        assertTrue(vm.contains(emitted, "        if (i == 0) return PerNetworkClone_0_0_1_RUNTIME_CODE;\n"));
        assertTrue(
            vm.contains(
                emitted,
                "        if (i == 0) return LibRainDeploy.decodedDependencyHashes(PerNetworkClone_0_0_1_DEPENDENCY_HASHES);\n"
            )
        );
        assertTrue(vm.contains(emitted, "        if (i == 0) return PerNetworkClone_0_0_1_MECHANISM_DATA;\n"));
        assertFalse(vm.contains(emitted, "DEPLOYED_ADDRESS"));
    }

    string constant NOTHING_DEPLOYED_ROOT = "fixture-lib/snapshot-clone/nothing-deployed";
    string constant UNREVERTABLE_DEPLOY_ROOT = "fixture-lib/snapshot-clone/unrevertable-deploy";
    string constant NO_MECHANISM_DATA_ROOT = "fixture-lib/snapshot-clone/no-mechanism-data";

    function externalWriteSuiteSnapshot(string memory root, EncodableDeploySuite memory suiteEncoded)
        external
        returns (string memory)
    {
        DeploySuite memory suite = suiteEncoded.lazy();
        return LibRainDeployCloneSnapshot.writeSuiteSnapshot(
            declaration(),
            LibRainDeployDeclaration.emptyIndex(),
            vm,
            SnapshotFile(root, "0_0_1", "Record", RAIN_SPDX_LICENSE_IDENTIFIER, RAIN_COPYRIGHT_TEXT),
            suite
        );
    }

    function externalReleasedMechanismData(string memory path) external view returns (string memory) {
        // slither-disable-next-line unused-return
        (bool declaresMechanismData,) = LibRainDeploySnapshot.recordedMechanismShape(vm, path);
        return LibRainDeployCloneSnapshot.releasedMechanismData(
            declaration(), vm, path, declaresMechanismData, "Record_0_0_1"
        );
    }

    /// A suite on no network, and a per-network suite on no network its payload carries, deploy nothing to record.
    function testWriterRefusesASuiteWhoseLocalDeployDeploysNothing() external {
        DeploySuite memory suite = exampleCloneReleaseSuite();
        suite.networks = new string[](0);
        vm.expectRevert(abi.encodeWithSelector(SnapshotNothingDeployed.selector, suite.suite));
        this.externalWriteSuiteSnapshot(NOTHING_DEPLOYED_ROOT, LibEncodableDeploySuite.encodable(suite));

        suite = LibRainDeployCloneMechanism.cloneSuite(perNetworkCloneRelease(), perNetworkCloneChainIds());
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.BASE;
        vm.expectRevert(abi.encodeWithSelector(SnapshotNothingDeployed.selector, suite.suite));
        this.externalWriteSuiteSnapshot(NOTHING_DEPLOYED_ROOT, LibEncodableDeploySuite.encodable(suite));
    }

    /// @return An implementation whose initialization deletes every state snapshot.
    function snapshotDeletingImplementation() internal pure returns (ExternalDeployment memory) {
        return LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockSnapshotDeletingCloneable).creationCode),
            type(MockSnapshotDeletingCloneable).runtimeCode
        );
    }

    /// @return A per-network clone on Arbitrum One of `snapshotDeletingImplementation()`.
    function snapshotDeletingSuite() internal pure returns (DeploySuite memory) {
        CloneNetworks memory clones = CloneNetworks({
            factory: LibRainDeploy.zoltuAddress(type(MockCloneFactory).creationCode),
            implementation: snapshotDeletingImplementation().deployedAddress,
            salt: bytes32(uint256(7)),
            networks: new ChainDeploy[](1)
        });
        clones.networks[0] = ChainDeploy({chainId: 42161, data: hex"01", deployedAddress: address(0)});
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] = DeployDependency({
            deployedAddress: clones.factory, codeHash: keccak256(type(MockCloneFactory).runtimeCode)
        });
        ExternalDeployment memory implementation = snapshotDeletingImplementation();
        dependencies[1] =
            DeployDependency({deployedAddress: implementation.deployedAddress, codeHash: implementation.codeHash});
        string[] memory networks = new string[](1);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        bytes memory runtimeCode = LibRainDeployClone.cloneRuntimeCode(clones.implementation);
        return DeploySuite({
            suite: "snapshot-deleting-clone@0_0_1",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(clones.implementation)),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(runtimeCode),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, abi.encode(clones))),
            networks: networks,
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// A local deploy that deletes the writer's state snapshot is refused rather than left behind.
    function testWriterRefusesALocalDeployWhoseStateSnapshotCannotBeReverted() external {
        DeploySuite memory suite = snapshotDeletingSuite();
        uint256 writerSnapshotId = vm.snapshotState() + 1;
        vm.expectRevert(abi.encodeWithSelector(SnapshotStateRevertFailed.selector, suite.suite, writerSnapshotId));
        this.externalWriteSuiteSnapshot(UNREVERTABLE_DEPLOY_ROOT, LibEncodableDeploySuite.encodable(suite));
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(UNREVERTABLE_DEPLOY_ROOT, true);
    }

    /// A one-address record declaring no `MECHANISM_DATA` has none to release.
    function testReleasedMechanismDataRefusesARecordWithoutMechanismData() external {
        string memory path = string.concat(NO_MECHANISM_DATA_ROOT, "/Record.sol");
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.createDir(NO_MECHANISM_DATA_ROOT, true);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.writeFile(
            path, string.concat("address constant DEPLOYED_ADDRESS = address(", vm.toString(address(1)), ");\n")
        );
        vm.expectRevert(abi.encodeWithSelector(FrozenSnapshotMechanismDataMissing.selector, path));
        this.externalReleasedMechanismData(path);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(NO_MECHANISM_DATA_ROOT, true);
    }
}
