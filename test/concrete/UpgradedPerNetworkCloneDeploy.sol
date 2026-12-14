// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {StdConstants} from "forge-std-1.17.0/src/StdConstants.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.60/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.60/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.60/src/lib/LibRainDeployZoltuMechanism.sol";
import {CloneDeploy} from "../../src/lib/LibRainDeployClone.sol";
import {ChainDeploy, LibRainDeployExtendedNetworks} from "../../src/lib/LibRainDeployExtendedNetworks.sol";
import {ExtendedNetworksDeclaration, LibRainDeployCloneMechanism} from "../../src/lib/LibRainDeployCloneMechanism.sol";
import {ExternalDeployBroadcast} from "../abstract/ExternalDeployBroadcast.sol";
import {
    onlyFirstRecordedNetworkSuites,
    perNetworkCloneNetworks,
    perNetworkCloneReleased
} from "../abstract/PerNetworkCloneDeploys.sol";
import {
    UpgradedPerNetworkCloneDeploys,
    upgradedCloneExternalDeployments,
    upgradedPerNetworkClone
} from "../abstract/UpgradedPerNetworkCloneDeploys.sol";
import {LibCloneReleases} from "../lib/LibCloneReleases.sol";
import {LibExtendedNetworksFixture} from "../lib/LibExtendedNetworksFixture.sol";
import {LibExternalDeployments} from "../lib/LibExternalDeployments.sol";
import {exampleCloneExternalDeployments} from "../abstract/ExampleCloneDeploys.sol";

/// @title UpgradedPerNetworkCloneDeploy
/// @notice `UpgradedPerNetworkCloneDeploys` as a broadcast script whose clone layer declares the extended networks a
/// test sets, under a record root of that test's own.
contract UpgradedPerNetworkCloneDeploy is UpgradedPerNetworkCloneDeploys, ExternalDeployBroadcast {
    /// The suite `sExtendedNetworks` is declared for.
    string internal sExtendedSuite;

    /// The networks declared for `sExtendedSuite`. Empty by default.
    ChainDeploy[] internal sExtendedNetworks;

    /// The record root the clone layer reads under once `declareExtendedNetworks` has run.
    string internal sExtendedRoot;

    /// Whether the declared release records Arbitrum One alone.
    bool internal sFirstNetworkOnly;

    function declaration()
        internal
        view
        override(UpgradedPerNetworkCloneDeploys, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployDeclaration.setNetworks(d, perNetworkCloneNetworks());
        LibRainDeployZoltuMechanism.extend(d);
        extendCloneLayer(d);
        LibExternalDeployments.add(d, exampleCloneExternalDeployments());
        LibExternalDeployments.add(d, upgradedCloneExternalDeployments());
        LibRainDeployDeclaration.addReleased(d, released());
        CloneDeploy[] memory clones = new CloneDeploy[](1);
        clones[0] = upgradedPerNetworkClone();
        LibCloneReleases.addClones(d, clones);
        return d;
    }

    /// @return The release, recording Arbitrum One alone once `recordFirstNetworkOnly` has run.
    function released() internal view returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = perNetworkCloneReleased();
        return sFirstNetworkOnly ? onlyFirstRecordedNetworkSuites(suites[0]) : suites;
    }

    /// Declares the release recording Arbitrum One alone, as one cut before the repo supported Polygon.
    function recordFirstNetworkOnly() external {
        sFirstNetworkOnly = true;
    }

    /// Extends `d` with the clone layer under the record root `declareExtendedNetworks` set, and its one declaration
    /// once it has run.
    function extendCloneLayer(DeployDeclaration memory d) internal view {
        LibRainDeployCloneMechanism.extend(d);
        if (bytes(sExtendedSuite).length == 0) {
            return;
        }
        LibRainDeployCloneMechanism.setExtendedNetworksRoot(d, sExtendedRoot);
        ExtendedNetworksDeclaration[] memory extended = new ExtendedNetworksDeclaration[](1);
        extended[0] = ExtendedNetworksDeclaration({suite: sExtendedSuite, networks: sExtendedNetworks});
        LibRainDeployCloneMechanism.setExtendedNetworks(d, extended);
    }

    /// Declares `networks` for `suite`, and records them as the build would under the fixture root, after removing
    /// whatever an earlier run left there.
    /// @param label The fixture root's directory under `fixture-lib/extended-networks`, one per test.
    /// @param suite The release's suite key.
    /// @param networks The networks it declares for that release.
    function setExtendedNetworks(string memory label, string memory suite, ChainDeploy[] memory networks) external {
        declareExtendedNetworks(label, suite, networks);
        LibRainDeployExtendedNetworks.writeExtendedNetworks(StdConstants.VM, sExtendedRoot, suite, networks);
    }

    /// `setExtendedNetworks` without the record: the fixture root holds none.
    /// @param label The fixture root's directory under `fixture-lib/extended-networks`, one per test.
    /// @param suite The release's suite key.
    /// @param networks The networks it declares for that release.
    function declareExtendedNetworks(string memory label, string memory suite, ChainDeploy[] memory networks) public {
        sExtendedRoot =
            LibExtendedNetworksFixture.freshRoot(StdConstants.VM, "fixture-lib/extended-networks", label, suite);
        sExtendedSuite = suite;
        delete sExtendedNetworks;
        for (uint256 i = 0; i < networks.length; i++) {
            sExtendedNetworks.push(networks[i]);
        }
    }
}
