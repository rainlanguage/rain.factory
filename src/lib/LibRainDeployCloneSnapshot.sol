// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibCodeGen} from "rain-sol-codegen-0.1.39/src/lib/LibCodeGen.sol";
import {LibFs} from "rain-sol-codegen-0.1.39/src/lib/LibFs.sol";
import {DeployDeclaration, DeploySuite, SnapshotFile} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {DeploySuiteIndex} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeploy} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {
    DEPENDENCY_HASHES_COMMENT,
    FrozenSnapshotMechanismDataAmbiguous,
    FrozenSnapshotMechanismDataMissing,
    FrozenSnapshotUnreadable,
    LibRainDeploySnapshot
} from "rain-deploy-0.1.61/src/lib/LibRainDeploySnapshot.sol";
import {CloneNetworks} from "./LibRainDeployClone.sol";
import {
    BEACON_PROXY_MECHANISM,
    BEACON_PROXY_PER_NETWORK_MECHANISM,
    CLONE_MECHANISM,
    CLONE_PER_NETWORK_MECHANISM,
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "./LibRainDeployCloneMechanism.sol";

/// Thrown when the state snapshot taken around a clone snapshot's local deploy could not be
/// reverted.
/// @param suite The suite whose snapshot was being written.
/// @param snapshotId The state snapshot that could not be reverted.
error SnapshotStateRevertFailed(string suite, uint256 snapshotId);

/// Thrown when a clone snapshot's local deploy left no nonzero address to read its code from.
/// @param suite The suite whose snapshot was being written.
error SnapshotNothingDeployed(string suite);

/// Thrown when a file in the frozen record carries the `BEACON_PROXY` marker more than once.
/// @param path The record file.
error FrozenSnapshotBeaconProxyMarkerAmbiguous(string path);

/// Thrown when a file in the frozen record carries the `BEACON_PROXY` marker and declares no `MECHANISM_DATA`.
/// @param path The record file.
error FrozenSnapshotBeaconProxyMechanismDataMissing(string path);

/// @title LibRainDeployCloneSnapshot
/// @notice The record a clone or beacon proxy release is frozen as, and how a released-suites lib reads it back.
/// The record carries the tagged `mechanismData` as `MECHANISM_DATA`, a per-network one's addresses the deploy's. A
/// legacy record carries the untagged payload there; its `BEACON_PROXY` marker and `DEPLOYED_ADDRESS_<chainId>`
/// constants say which tag it gets.
library LibRainDeployCloneSnapshot {
    /// This package's soldeer name: the remapping prefix a consumer reaches it by.
    string constant PACKAGE_NAME = "rain-factory";

    string constant SOURCE_ROOT = "src";

    /// Where the mechanism constants are declared, below `SOURCE_ROOT`.
    string constant CLONE_MECHANISM_SOURCE_SUBPATH = "lib/LibRainDeployCloneMechanism.sol";

    /// The name of the beacon proxy marker. A line holding it anywhere but as the writer's declaration of it is not
    /// the writer's.
    string constant BEACON_PROXY_NAME = "BEACON_PROXY";

    string constant BEACON_PROXY_DECLARATION = "bool constant BEACON_PROXY = true;";

    /// The marker a beacon proxy record carries, as the writer emits it.
    string constant BEACON_PROXY_MARKER = "\n/// @dev Marks a beacon proxy record: its factory call's `implementation` is the\n"
        "/// beacon.\nbool constant BEACON_PROXY = true;\n";

    string constant REGISTRY_BEACON_PROXY_DECLARATION = "bool constant REGISTRY_BEACON_PROXY = true;";

    /// The marker a registry beacon proxy record carries, as the writer emits it.
    string constant REGISTRY_BEACON_PROXY_MARKER = "\n/// @dev Marks a registry beacon proxy record: its factory call resolves its\n"
        "/// beacon from a config registry.\nbool constant REGISTRY_BEACON_PROXY = true;\n";

    /// The record body of a clone or beacon proxy suite.
    /// @param vm The Vm instance for string operations.
    /// @param addresses For a per-network suite, its address on each payload network in payload order.
    /// @param runtime A nonzero address it was deployed at locally: its `DEPLOYED_ADDRESS` when not per network.
    /// @param suite The suite.
    /// @return The record's constants.
    function cloneSnapshotConstants(Vm vm, address[] memory addresses, address runtime, DeploySuite memory suite)
        internal
        view
        returns (string memory)
    {
        bool beaconProxy = LibRainDeployCloneMechanism.isBeaconProxy(suite);
        bool registryBeaconProxy = LibRainDeployCloneMechanism.isRegistryBeaconProxy(suite);
        string memory addressConstants;
        string memory mechanismDataComment;
        bytes memory mechanismData = suite.mechanismData.get();
        if (LibRainDeployCloneMechanism.isPerNetwork(suite)) {
            addressConstants = perNetworkAddressConstants(vm, addresses, suite);
            mechanismData = perNetworkMechanismData(addresses, suite);
            mechanismDataComment = beaconProxy
                ? "/// @dev The beacon proxy factory call this release was cut with: the\n"
                "/// tagged `abi.encode`d `CloneNetworks` a released suite carries as its\n" "/// `mechanismData`."
                : "/// @dev The clone factory call this release was cut with: the\n"
                "/// tagged `abi.encode`d `CloneNetworks` a released suite carries as its\n" "/// `mechanismData`.";
        } else {
            addressConstants = LibCodeGen.addressConstantString(
                vm,
                beaconProxy
                    ? "/// @dev The deterministic deploy address of the beacon proxy, through its\n"
                    "/// factory's beacon-proxy open salt."
                    : registryBeaconProxy
                        ? "/// @dev The deterministic deploy address of the registry beacon proxy, through\n"
                        "/// its factory's registry-beacon-proxy open salt."
                        : "/// @dev The deterministic deploy address of the EIP-1167 clone, through its\n"
                        "/// factory's open salt.",
                "DEPLOYED_ADDRESS",
                runtime
            );
            mechanismDataComment = beaconProxy
                ? "/// @dev The beacon proxy factory call this release was cut with: the\n"
                "/// tagged `abi.encode`d `CloneParams` a released suite carries as its\n" "/// `mechanismData`."
                : registryBeaconProxy
                    ? "/// @dev The registry beacon proxy factory call this release was cut with: the\n"
                    "/// tagged `abi.encode`d `RegistryBeaconProxyParams` a released suite carries\n"
                    "/// as its `mechanismData`."
                    : "/// @dev The clone factory call this release was cut with: the\n"
                    "/// tagged `abi.encode`d `CloneParams` a released suite carries as its\n" "/// `mechanismData`.";
        }
        return string.concat(
            beaconProxy ? BEACON_PROXY_MARKER : registryBeaconProxy ? REGISTRY_BEACON_PROXY_MARKER : "",
            addressConstants,
            codeConstants(vm, runtime, suite),
            LibCodeGen.bytesConstantString(vm, mechanismDataComment, "MECHANISM_DATA", mechanismData)
        );
    }

    /// @param vm The Vm instance for string operations.
    /// @param runtime The address the suite was deployed at locally.
    /// @param suite The suite.
    /// @return The record's `CREATION_CODE`, `RUNTIME_CODE` and `DEPENDENCY_HASHES` constants.
    function codeConstants(Vm vm, address runtime, DeploySuite memory suite) internal view returns (string memory) {
        return string.concat(
            LibCodeGen.bytesConstantString(
                vm, "/// @dev The creation bytecode of the contract.", "CREATION_CODE", suite.creationCode.get()
            ),
            LibCodeGen.bytesConstantString(
                vm, "/// @dev The runtime bytecode of the contract.", "RUNTIME_CODE", runtime.code
            ),
            LibCodeGen.bytesConstantString(
                vm,
                DEPENDENCY_HASHES_COMMENT,
                "DEPENDENCY_HASHES",
                LibRainDeploy.encodedDependencyHashes(suite.dependencies.get())
            )
        );
    }

    /// @param addresses A per-network suite's address on each payload network, in payload order.
    /// @param suite The suite.
    /// @return Its tagged `mechanismData` with each network's `deployedAddress` set to its entry in `addresses`.
    function perNetworkMechanismData(address[] memory addresses, DeploySuite memory suite)
        internal
        view
        returns (bytes memory)
    {
        CloneNetworks memory clones = LibRainDeployCloneMechanism.cloneNetworks(suite);
        for (uint256 i = 0; i < clones.networks.length; i++) {
            clones.networks[i].deployedAddress = addresses[i];
        }
        return abi.encode(LibRainDeployCloneMechanism.mechanismTag(suite.mechanismData.get()), abi.encode(clones));
    }

    /// @param vm The Vm instance for string operations.
    /// @param addresses A per-network suite's address on each payload network, in payload order.
    /// @param suite The suite.
    /// @return Its `DEPLOYED_ADDRESS_<chainId>` constants.
    function perNetworkAddressConstants(Vm vm, address[] memory addresses, DeploySuite memory suite)
        internal
        view
        returns (string memory)
    {
        CloneNetworks memory clones = LibRainDeployCloneMechanism.cloneNetworks(suite);
        string memory addressConstants = "";
        bool beaconProxy = LibRainDeployCloneMechanism.isBeaconProxy(suite);
        for (uint256 i = 0; i < clones.networks.length; i++) {
            string memory chainId = vm.toString(clones.networks[i].chainId);
            addressConstants = string.concat(
                addressConstants,
                LibCodeGen.addressConstantString(
                    vm,
                    string.concat(
                        beaconProxy
                            ? "/// @dev The deterministic deploy address of the beacon proxy on chain id\n/// "
                            : "/// @dev The deterministic deploy address of the EIP-1167 clone on chain id\n/// ",
                        chainId,
                        beaconProxy
                            ? ", through its factory's beacon-proxy open salt with that network's init data."
                            : ", through its factory's open salt with that network's init data."
                    ),
                    string.concat("DEPLOYED_ADDRESS_", chainId),
                    addresses[i]
                )
            );
        }
        return addressConstants;
    }

    /// Writes the record of a clone or beacon proxy suite into `snapshotDir`.
    /// @param vm The Vm instance for file operations.
    /// @param snapshotDir The checked directory to write into.
    /// @param contractName The contract the snapshot describes.
    /// @param spdxLicenseIdentifier The SPDX licence identifier the written snapshot declares.
    /// @param copyrightText The copyright text the written snapshot declares.
    /// @param suite The suite.
    /// @param addresses As `cloneSnapshotConstants`.
    /// @param runtime As `cloneSnapshotConstants`.
    function writeCloneSnapshotFile(
        Vm vm,
        string memory snapshotDir,
        string memory contractName,
        string memory spdxLicenseIdentifier,
        string memory copyrightText,
        DeploySuite memory suite,
        address[] memory addresses,
        address runtime
    ) internal {
        LibFs.buildFileForContract(
            vm,
            runtime,
            snapshotDir,
            contractName,
            spdxLicenseIdentifier,
            copyrightText,
            cloneSnapshotConstants(vm, addresses, runtime, suite)
        );
    }

    /// @param suite The suite deployed.
    /// @param deployed `deployLocally`'s addresses, one per `suite.networks` entry.
    /// @return The first nonzero one.
    function runtimeAddress(DeploySuite memory suite, address[] memory deployed) internal pure returns (address) {
        for (uint256 i = 0; i < deployed.length; i++) {
            if (deployed[i] != address(0)) {
                return deployed[i];
            }
        }
        revert SnapshotNothingDeployed(suite.suite);
    }

    /// @param d The declaration.
    /// @param suite A per-network suite.
    /// @return `LibRainDeployCloneMechanism.deployedAddress` on each payload network's chain id, in payload order.
    function payloadAddresses(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (address[] memory)
    {
        CloneNetworks memory clones = LibRainDeployCloneMechanism.cloneNetworks(suite);
        address[] memory addresses = new address[](clones.networks.length);
        for (uint256 i = 0; i < clones.networks.length; i++) {
            addresses[i] = LibRainDeployCloneMechanism.deployedAddress(d, suite, clones.networks[i].chainId);
        }
        return addresses;
    }

    /// @param vm The Vm instance for string operations.
    /// @param path The record file the lines were read from.
    /// @param lines Its `recordLines`.
    /// @return The record's `MECHANISM_DATA` declarations.
    /// @return Its beacon proxy markers.
    /// @return Its registry beacon proxy markers.
    function recordedMarkerCounts(Vm vm, string memory path, string[] memory lines)
        internal
        pure
        returns (uint256, uint256, uint256)
    {
        uint256 mechanismData = 0;
        uint256 markers = 0;
        uint256 registryMarkers = 0;
        bytes32 markerHash = keccak256(bytes(BEACON_PROXY_DECLARATION));
        bytes32 registryMarkerHash = keccak256(bytes(REGISTRY_BEACON_PROXY_DECLARATION));
        for (uint256 i = 0; i < lines.length; i++) {
            if (keccak256(bytes(lines[i])) == markerHash) {
                markers++;
            } else if (keccak256(bytes(lines[i])) == registryMarkerHash) {
                registryMarkers++;
            } else if (vm.contains(lines[i], BEACON_PROXY_NAME)) {
                revert FrozenSnapshotUnreadable(path);
            } else if (vm.indexOf(lines[i], LibRainDeploySnapshot.MECHANISM_DATA_DECLARATION) == 0) {
                mechanismData++;
            } else if (vm.contains(lines[i], LibRainDeploySnapshot.MECHANISM_DATA_NAME)) {
                revert FrozenSnapshotUnreadable(path);
            }
        }
        return (mechanismData, markers, registryMarkers);
    }

    /// The tag a frozen record's markers say its release carries; zero for a record with no `MECHANISM_DATA`.
    /// @param vm The Vm instance for string operations.
    /// @param path The record file the lines were read from.
    /// @param lines Its `recordLines`.
    /// @return The tag.
    function recordedMechanismTag(Vm vm, string memory path, string[] memory lines) internal pure returns (bytes32) {
        // Only whether the record is per network is needed, not its addresses.
        // slither-disable-next-line unused-return
        (uint256[] memory chainIds,) = LibRainDeploySnapshot.recordedDeployedAddresses(vm, path, lines);
        (uint256 mechanismData, uint256 markers, uint256 registryMarkers) = recordedMarkerCounts(vm, path, lines);
        if (mechanismData > 1) {
            revert FrozenSnapshotMechanismDataAmbiguous(path);
        }
        if (markers + registryMarkers > 1) {
            revert FrozenSnapshotBeaconProxyMarkerAmbiguous(path);
        }
        if (mechanismData == 0) {
            if (markers + registryMarkers != 0) {
                revert FrozenSnapshotBeaconProxyMechanismDataMissing(path);
            }
            if (chainIds.length != 0) {
                revert FrozenSnapshotMechanismDataMissing(path);
            }
            return bytes32(0);
        }
        if (registryMarkers != 0) {
            if (chainIds.length != 0) {
                revert FrozenSnapshotUnreadable(path);
            }
            return REGISTRY_BEACON_PROXY_MECHANISM;
        }
        if (markers != 0) {
            return chainIds.length == 0 ? BEACON_PROXY_MECHANISM : BEACON_PROXY_PER_NETWORK_MECHANISM;
        }
        return chainIds.length == 0 ? CLONE_MECHANISM : CLONE_PER_NETWORK_MECHANISM;
    }

    /// @param tag A record's tag, nonzero.
    /// @param prefix The prefix the record's constants are aliased under.
    /// @return The Solidity expression a released-suites lib gives the release's `mechanismData`, its tag named.
    function releasedMechanismDataExpression(bytes32 tag, string memory prefix) internal pure returns (string memory) {
        return string.concat("abi.encode(", mechanismConstantName(tag), ", ", prefix, "_MECHANISM_DATA)");
    }

    /// @param tag A mechanism tag.
    /// @return The name `LibRainDeployCloneMechanism.sol` declares it under.
    function mechanismConstantName(bytes32 tag) internal pure returns (string memory) {
        return tag == CLONE_MECHANISM
            ? "CLONE_MECHANISM"
            : tag == CLONE_PER_NETWORK_MECHANISM
                ? "CLONE_PER_NETWORK_MECHANISM"
                : tag == BEACON_PROXY_MECHANISM
                    ? "BEACON_PROXY_MECHANISM"
                    : tag == REGISTRY_BEACON_PROXY_MECHANISM
                        ? "REGISTRY_BEACON_PROXY_MECHANISM"
                        : "BEACON_PROXY_PER_NETWORK_MECHANISM";
    }

    /// The root a lib in THIS repo's lib dir reaches `SOURCE_ROOT` by.
    function factoryImportRootInThisRepo() internal pure returns (string memory) {
        return "../";
    }

    /// The root a generated lib reaches this package's `SOURCE_ROOT` by: `rain-factory-<version>/src/` when `toml`
    /// pins a rain-factory dependency, else `factoryImportRootInThisRepo`, the tree being this repo.
    /// @param vm The Vm instance for TOML operations.
    /// @param toml The manifest contents to read the pin from.
    /// @return The root.
    function factoryImportRootForToml(Vm vm, string memory toml) internal view returns (string memory) {
        string memory key = string.concat(".dependencies.", PACKAGE_NAME);
        if (!vm.keyExistsToml(toml, key)) {
            return factoryImportRootInThisRepo();
        }
        string memory versionKey = string.concat(key, ".version");
        string memory version =
            vm.keyExistsToml(toml, versionKey) ? vm.parseTomlString(toml, versionKey) : vm.parseTomlString(toml, key);
        return string.concat(PACKAGE_NAME, "-", version, "/", SOURCE_ROOT, "/");
    }

    /// Whether a record's `MECHANISM_DATA` is untagged: its leading word is `abi.encode(bytes)`'s offset.
    /// @param vm The Vm instance for string operations.
    /// @param path The record file the lines were read from.
    /// @param lines Its `recordLines`, declaring `MECHANISM_DATA`.
    /// @return Whether it is a legacy record.
    function isLegacyRecord(Vm vm, string memory path, string[] memory lines) internal pure returns (bool) {
        return LibRainDeploySnapshot.leadingMechanismDataWord(vm, path, lines) == bytes32(uint256(0x20));
    }

    /// The tag a legacy clone or beacon proxy record's markers say its release carries; zero for a record with no
    /// `MECHANISM_DATA` or a tagged one.
    /// @param vm The Vm instance for file and string operations.
    /// @param path A record file.
    /// @return The tag.
    function legacyRecordTag(Vm vm, string memory path) internal view returns (bytes32) {
        string[] memory lines = LibRainDeploySnapshot.recordLines(vm, path, vm.readFile(path));
        // Only whether the record declares `MECHANISM_DATA` is needed.
        // slither-disable-next-line unused-return
        (bool mechanismData,) = LibRainDeploySnapshot.recordedMechanismShape(vm, path, lines);
        if (!mechanismData || !isLegacyRecord(vm, path, lines)) {
            return bytes32(0);
        }
        return recordedMechanismTag(vm, path, lines);
    }

    /// @return `legacyRecordTag` of the record: the id of a legacy clone or beacon proxy record, else zero.
    function legacyRecordId(DeployDeclaration memory, Vm vm, string memory path) internal view returns (bytes32) {
        return legacyRecordTag(vm, path);
    }

    /// Deploys `suite` locally under a reverted state snapshot and writes its record. Its dependency closure is placed
    /// first, outside the snapshot, and left placed, so a later suite sharing it does not deploy it again.
    /// @return The path written.
    function writeSuiteSnapshot(
        DeployDeclaration memory d,
        DeploySuiteIndex memory index,
        Vm vm,
        SnapshotFile memory file,
        DeploySuite memory suite
    ) internal returns (string memory) {
        LibRainDeployCloneMechanism.placeDependencyClosures(d, index, vm, suite);
        uint256 snapshotId = vm.snapshotState();
        address[] memory deployed = LibRainDeployCloneMechanism.deployLocally(d, index, vm, suite);
        writeCloneSnapshotFile(
            vm,
            LibRainDeploySnapshot.dirForSnapshot(file.root, file.dir),
            file.contractName,
            file.spdxLicenseIdentifier,
            file.copyrightText,
            suite,
            LibRainDeployCloneMechanism.isPerNetwork(suite) ? payloadAddresses(d, suite) : deployed,
            runtimeAddress(suite, deployed)
        );
        if (!vm.revertToState(snapshotId)) {
            revert SnapshotStateRevertFailed(suite.suite, snapshotId);
        }
        return LibRainDeploySnapshot.pathForSnapshot(file.root, file.dir, file.contractName);
    }

    /// Refuses `FrozenSnapshotMechanismDataMissing` for a record with no `MECHANISM_DATA`.
    /// @return The expression of the released suite's `mechanismData`: the record's `MECHANISM_DATA` tagged by its
    /// markers for a legacy record, verbatim for a tagged one.
    function releasedMechanismData(
        DeployDeclaration memory,
        Vm vm,
        string memory path,
        bool declaresMechanismData,
        string memory prefix
    ) internal view returns (string memory) {
        if (!declaresMechanismData) {
            revert FrozenSnapshotMechanismDataMissing(path);
        }
        string[] memory lines = LibRainDeploySnapshot.recordLines(vm, path, vm.readFile(path));
        if (isLegacyRecord(vm, path, lines)) {
            return releasedMechanismDataExpression(recordedMechanismTag(vm, path, lines), prefix);
        }
        return string.concat(prefix, "_MECHANISM_DATA");
    }

    /// The import `releasedMechanismDataExpression` needs for `tag`. The root core passes reaches rain-deploy, not
    /// this package, so this package's root is read from the handler's `CloneLayerConfig.factoryImportRoot`.
    /// @param d The declaration carrying the handler.
    /// @param tag A mechanism tag.
    /// @return The import line.
    function releasedImportForTag(DeployDeclaration memory d, bytes32 tag) internal pure returns (string memory) {
        return string.concat(
            "import {",
            mechanismConstantName(tag),
            "} from \"",
            LibRainDeployCloneMechanism.layerConfig(d).factoryImportRoot,
            CLONE_MECHANISM_SOURCE_SUBPATH,
            "\";\n"
        );
    }

    /// @return `releasedImportForTag` of `CLONE_MECHANISM`.
    function releasedCloneImport(DeployDeclaration memory d, string memory) internal pure returns (string memory) {
        return releasedImportForTag(d, CLONE_MECHANISM);
    }

    /// @return `releasedImportForTag` of `CLONE_PER_NETWORK_MECHANISM`.
    function releasedClonePerNetworkImport(DeployDeclaration memory d, string memory)
        internal
        pure
        returns (string memory)
    {
        return releasedImportForTag(d, CLONE_PER_NETWORK_MECHANISM);
    }

    /// @return `releasedImportForTag` of `BEACON_PROXY_MECHANISM`.
    function releasedBeaconProxyImport(DeployDeclaration memory d, string memory)
        internal
        pure
        returns (string memory)
    {
        return releasedImportForTag(d, BEACON_PROXY_MECHANISM);
    }

    /// @return `releasedImportForTag` of `BEACON_PROXY_PER_NETWORK_MECHANISM`.
    function releasedBeaconProxyPerNetworkImport(DeployDeclaration memory d, string memory)
        internal
        pure
        returns (string memory)
    {
        return releasedImportForTag(d, BEACON_PROXY_PER_NETWORK_MECHANISM);
    }

    /// @return `releasedImportForTag` of `REGISTRY_BEACON_PROXY_MECHANISM`.
    function releasedRegistryBeaconProxyImport(DeployDeclaration memory d, string memory)
        internal
        pure
        returns (string memory)
    {
        return releasedImportForTag(d, REGISTRY_BEACON_PROXY_MECHANISM);
    }
}
