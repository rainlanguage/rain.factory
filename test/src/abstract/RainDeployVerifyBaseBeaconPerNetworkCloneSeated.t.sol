// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {CLONE_PER_NETWORK_MECHANISM} from "../../../src/lib/LibRainDeployCloneMechanism.sol";
import {LibRainDeployBeaconDeclarationChecks} from "../../../src/lib/LibRainDeployBeaconDeclarationChecks.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {ChainBeacon} from "../../../src/lib/LibRainDeployBeacon.sol";
import {CLONE_ARTIFACT_PATH, CloneNetworks, LibRainDeployClone} from "../../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy} from "../../../src/lib/LibRainDeployExtendedNetworks.sol";
import {LibRainDeploy} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {MockCloneFactory} from "../../concrete/MockCloneFactory.sol";
import {MockChainRefusingCloneable} from "../../concrete/MockChainRefusingCloneable.sol";
import {LibBeaconDeclarations} from "../../lib/LibBeaconDeclarations.sol";
import {BeaconVerifyFixture} from "../../abstract/BeaconVerifyFixture.sol";
import {LibExternalDeployments} from "../../lib/LibExternalDeployments.sol";
import {LibLazyBytes} from "rain-deploy-0.1.61/src/lib/LibLazyBytes.sol";

/// @title RainDeployVerifyBaseBeaconPerNetworkCloneSeatedTest
/// @notice `LibRainDeployBeaconResolution.checkSeatedState` deploys only the beacon network's own clone of a
/// per-network clone beacon suite.
contract RainDeployVerifyBaseBeaconPerNetworkCloneSeatedTest is BeaconVerifyFixture {
    using LibBeaconDeclarations for ChainBeacon[];

    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d = super.declaration();
        LibExternalDeployments.add(d, chainRefusingExternalDeployments());
        return d;
    }

    function chainRefusingExternalDeployments() internal pure returns (ExternalDeployment[] memory) {
        ExternalDeployment[] memory deployments = new ExternalDeployment[](2);
        deployments[0] = LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockCloneFactory).creationCode), type(MockCloneFactory).runtimeCode
        );
        deployments[1] = LibExternalDeployments.at(
            LibRainDeploy.zoltuAddress(type(MockChainRefusingCloneable).creationCode),
            type(MockChainRefusingCloneable).runtimeCode
        );
        return deployments;
    }

    /// `chainRefusingExternalDeployments` as dependencies.
    function chainRefusingDependencies() internal pure returns (DeployDependency[] memory) {
        return LibExternalDeployments.dependencies(chainRefusingExternalDeployments());
    }

    /// @inheritdoc BeaconVerifyFixture
    function releasedSuites() internal pure override returns (DeploySuite[] memory) {
        DeploySuite[] memory fixture = super.releasedSuites();
        DeploySuite[] memory released = new DeploySuite[](fixture.length + 1);
        for (uint256 i = 0; i < fixture.length; i++) {
            released[i] = fixture[i];
        }
        DeployDependency[] memory dependencies = chainRefusingDependencies();
        address factory = dependencies[0].deployedAddress;
        address implementation = dependencies[1].deployedAddress;
        CloneNetworks memory clones = CloneNetworks({
            factory: factory, implementation: implementation, salt: bytes32(uint256(7)), networks: new ChainDeploy[](2)
        });
        // Each network's clone refuses the other network's chain id.
        clones.networks[0] = ChainDeploy({chainId: 42161, data: abi.encode(uint256(8453)), deployedAddress: address(0)});
        clones.networks[1] = ChainDeploy({chainId: 8453, data: abi.encode(uint256(42161)), deployedAddress: address(0)});
        bytes memory runtimeCode = LibRainDeployClone.cloneRuntimeCode(implementation);
        released[fixture.length] = DeploySuite({
            suite: "chain-refusing-clone-beacon@0_0_1",
            creationCode: LibLazyBytes.inlined(LibRainDeployClone.cloneCreationCode(implementation)),
            storedDeployedAddress: address(0),
            storedBytecodeHash: keccak256(runtimeCode),
            storedRuntimeCode: LibLazyBytes.inlined(runtimeCode),
            artifactPath: CLONE_ARTIFACT_PATH,
            dependencies: LibLazyBytes.inlined(
                LibRainDeploy.onNetworks(dependencies, LibRainDeploy.supportedNetworks())
            ),
            mechanismData: LibLazyBytes.inlined(abi.encode(CLONE_PER_NETWORK_MECHANISM, abi.encode(clones))),
            networks: new string[](0),
            describedByMeta: LibLazyBytes.empty()
        });
        return released;
    }

    /// External wrapper for `checkDeclaration`, which resolves every declared beacon on the declaration's networks.
    function externalCheckDeclaration() external {
        LibRainDeployBeaconDeclarationChecks.checkDeclaration(declaration());
    }

    function testPerNetworkCloneBeaconSuiteResolvesOnArbitrum() external {
        sBeacons.declare(42161, bySuite("chain-refusing-clone-beacon@0_0_1", address(0)));
        supportOnly(LibRainDeploy.ARBITRUM_ONE, "");
        this.externalCheckDeclaration();
    }

    function testPerNetworkCloneBeaconSuiteResolvesOnBase() external {
        sBeacons.declare(8453, bySuite("chain-refusing-clone-beacon@0_0_1", address(0)));
        supportOnly(LibRainDeploy.BASE, "");
        this.externalCheckDeclaration();
    }
}
