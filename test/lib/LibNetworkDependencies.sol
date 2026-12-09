// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {DeployDependency, NetworkDependency} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";

/// @title LibNetworkDependencies
/// @notice Edits to a suite's declared network dependencies.
library LibNetworkDependencies {
    /// `dependencies` without any entry at `dependency`, on any network.
    function without(NetworkDependency[] memory dependencies, address dependency)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        NetworkDependency[] memory kept = new NetworkDependency[](dependencies.length);
        uint256 count = 0;
        for (uint256 i = 0; i < dependencies.length; i++) {
            if (dependencies[i].dependency.deployedAddress != dependency) {
                kept[count++] = dependencies[i];
            }
        }
        assembly ("memory-safe") {
            mstore(kept, count)
        }
        return kept;
    }

    /// `dependencies` with every entry at `replacement.deployedAddress`, on every network, declaring `replacement`.
    function replacing(NetworkDependency[] memory dependencies, DeployDependency memory replacement)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        for (uint256 i = 0; i < dependencies.length; i++) {
            if (dependencies[i].dependency.deployedAddress == replacement.deployedAddress) {
                dependencies[i].dependency = replacement;
            }
        }
        return dependencies;
    }
}
