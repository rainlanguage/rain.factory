// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase,
    SnapshotFile
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "rain-deploy-0.1.60/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployCloneMechanism} from "../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibRainDeploySnapshot} from "rain-deploy-0.1.60/src/lib/LibRainDeploySnapshot.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {EncodableDeploySuite, LibEncodableDeploySuite} from "../lib/LibEncodableDeploySuite.sol";

/// @title ExternalDeploySuites
/// @notice Every reader of the declaration, exposed externally so a plain
/// `Test` contract can drive them and `vm.expectRevert` lands at the right call
/// depth.
///
/// Here rather than on each fixture because every fixture needs all of them,
/// and a declaration that is refused has to be refused on ALL of them — a
/// wrapper a fixture forgot to carry is a reader nothing checks that fixture
/// through.
abstract contract ExternalDeploySuites is RainDeploySuitesBase {
    function externalReleased() external view returns (EncodableDeploySuite[] memory) {
        return LibEncodableDeploySuite.encodable(declaration().released);
    }

    /// @return The id of each of the declaration's mechanisms, in order.
    function externalMechanismIds() external view returns (bytes32[] memory) {
        DeployDeclaration memory d = declaration();
        bytes32[] memory ids = new bytes32[](d.mechanisms.length);
        for (uint256 i = 0; i < ids.length; i++) {
            ids[i] = d.mechanisms[i].id;
        }
        return ids;
    }

    function externalAllSuites() external view returns (EncodableDeploySuite[] memory) {
        return LibEncodableDeploySuite.encodable(allSuites(declaration()));
    }

    function externalSuiteByName(string memory requested) external view returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(suiteByName(declaration(), requested));
    }

    function externalSuiteIndex(string memory requested) external view returns (uint256) {
        return suiteIndex(allSuites(declaration()), requested);
    }

    function externalSuiteIndexIn(EncodableDeploySuite[] memory suites, string memory requested)
        external
        pure
        returns (uint256)
    {
        return suiteIndex(LibEncodableDeploySuite.lazy(suites), requested);
    }

    function externalSuiteNames() external view returns (string memory) {
        return suiteNames(declaration());
    }

    function externalNetworks() external view returns (string[] memory) {
        return declaration().networks;
    }

    function externalCheckSuiteKey(uint256 index, string memory suite) external pure {
        checkSuiteKey(index, suite);
    }

    /// @return The id of the mechanism `mechanismIndexOf` resolves for `suite`.
    function externalMechanismOf(EncodableDeploySuite memory suite) external view returns (bytes32) {
        DeployDeclaration memory d = declaration();
        return d.mechanisms[mechanismIndexOf(d, suite.lazy())].id;
    }

    function externalDeployedAddress(EncodableDeploySuite memory suite, uint256 chainId)
        external
        view
        returns (address)
    {
        return deployedAddress(declaration(), suite.lazy(), chainId);
    }

    function externalDeployedAddresses(EncodableDeploySuite memory suite) external view returns (address[] memory) {
        return deployedAddresses(declaration(), suite.lazy());
    }

    function externalRecordedAddress(EncodableDeploySuite memory suite, uint256 chainId)
        external
        view
        returns (address)
    {
        return recordedAddress(declaration(), suite.lazy(), chainId);
    }

    function externalRecordedAddresses(EncodableDeploySuite memory suite)
        external
        view
        returns (bool[] memory, address[] memory)
    {
        return recordedAddresses(declaration(), suite.lazy());
    }

    function externalDeployStepData(EncodableDeploySuite memory suite, uint256 chainId)
        external
        view
        returns (bytes memory)
    {
        return deployStepData(declaration(), suite.lazy(), chainId);
    }

    function externalRunDeployStep(
        Vm stepVm,
        EncodableDeploySuite memory encodedSuite,
        string memory network,
        address deployer,
        bytes memory data
    ) external returns (address) {
        DeploySuite memory suite = encodedSuite.lazy();
        return deployStep(declaration(), suite)(stepVm, network, deployer, data);
    }

    /// @return The suite's address on each of its networks, every in-play network deployed.
    function externalDeployLocally(Vm localVm, EncodableDeploySuite memory suite) external returns (address[] memory) {
        return LibRainDeployCloneMechanism.deployLocally(
            declaration(), LibRainDeployDeclaration.emptyIndex(), localVm, suite.lazy()
        );
    }

    function externalDeployLocallyOnNetwork(Vm localVm, string memory network, EncodableDeploySuite memory suite)
        external
        returns (address)
    {
        return deployLocally(localContext(localVm, network), suite.lazy());
    }

    function externalDeployLocallyOnChain(Vm localVm, string memory network, EncodableDeploySuite memory suite)
        external
    {
        deployLocallyOnChain(localContext(localVm, network), suite.lazy());
    }

    function localContext(Vm localVm, string memory network) internal view returns (LocalDeployContext memory) {
        return LocalDeployContext({
            d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: localVm, network: network
        });
    }

    /// @return `suite` as `addRecordedNetworks` leaves it.
    function externalAddRecordedNetworks(EncodableDeploySuite memory encodedSuite)
        external
        view
        returns (EncodableDeploySuite memory)
    {
        DeploySuite memory suite = encodedSuite.lazy();
        addRecordedNetworks(declaration(), suite);
        return LibEncodableDeploySuite.encodable(suite);
    }

    function externalCheckNetworkFrozen(
        EncodableDeploySuite memory frozen,
        string memory network,
        uint256 chainId,
        address where
    ) external view {
        checkNetworkFrozen(declaration(), frozen.lazy(), network, chainId, where);
    }

    function externalCheckNetworksFrozen(
        EncodableDeploySuite memory frozen,
        EncodableDeploySuite memory onNetworks,
        string[] memory networks
    ) external view {
        checkNetworksFrozen(declaration(), frozen.lazy(), onNetworks.lazy(), networks);
    }

    function externalCheckOnChain(
        EncodableDeploySuite memory suite,
        string memory network,
        uint256 chainId,
        address deployed
    ) external {
        checkOnChain(declaration(), suite.lazy(), network, chainId, deployed);
    }

    function externalLogVerification(
        Vm logVm,
        string[] memory networks,
        EncodableDeploySuite memory suite,
        address[] memory deployed
    ) external {
        logVerification(declaration(), logVm, networks, suite.lazy(), deployed);
    }

    function externalWriteSuiteSnapshot(
        Vm fileVm,
        string memory root,
        string memory dir,
        string memory contractName,
        string memory spdxLicenseIdentifier,
        string memory copyrightText,
        EncodableDeploySuite memory suite
    ) external returns (string memory) {
        return writeSuiteSnapshot(
            declaration(),
            LibRainDeployDeclaration.emptyIndex(),
            fileVm,
            SnapshotFile(root, dir, contractName, spdxLicenseIdentifier, copyrightText),
            suite.lazy()
        );
    }

    /// @return The released-lib expression of the record at `path`, by the mechanism its record declares.
    function externalReleasedMechanismData(Vm fileVm, string memory path, string memory prefix)
        external
        view
        returns (string memory)
    {
        DeployDeclaration memory d = declaration();
        // slither-disable-next-line unused-return
        (bool declaresMechanismData,) = LibRainDeploySnapshot.recordedMechanismShape(fileVm, path);
        uint256 mechanism = LibRainDeployDeclaration.mechanismIndexById(
            d, LibRainDeploySnapshot.recordedMechanismId(d, fileVm, path), path
        );
        return d.mechanisms[mechanism].releasedMechanismData(d, fileVm, path, declaresMechanismData, prefix);
    }
}
