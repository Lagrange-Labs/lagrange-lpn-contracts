// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {readExecutorConfig} from "./QueryFeeConfig.sol";
import {console} from "forge-std/console.sol";
import {DeploymentUtils} from "./utils/DeploymentUtils.sol";
import {QueryExecutor} from "../src/v2/QueryExecutor.sol";
import {LagrangeQueryRouter} from "../src/v2/LagrangeQueryRouter.sol";

/// @notice Deploys a replacement QueryExecutor on each chain selected by ENV.
/// @dev Run copy-verifier.sh with the matching verifier before compiling.
/// @dev Only dev-0, dev-1 and dev-3 switch the default automatically. Elsewhere
/// the router owner must call setDefaultQueryExecutor via the multisig.
contract UpdateQueryExecutors is DeploymentUtils {
    /// @notice Checks the verifier and processes all chains in the environment.
    function run() external {
        checkVerifier();

        string[] memory chains = getChainsForEnv();
        for (uint256 i = 0; i < chains.length; i++) {
            upgradeChain(chains[i]);
        }
    }

    /// @notice Deploys a new QueryExecutor and leaves the previous executor enabled.
    /// @param chain The chain on which to deploy the executor.
    function upgradeChain(string memory chain) public {
        QueryExecutor.Config memory config = readExecutorConfig();
        vm.createSelectFork(chain);

        LagrangeQueryRouter router = getRouter();
        QueryExecutor oldExecutor =
            QueryExecutor(address(router.getDefaultQueryExecutor()));

        // Requires a router with LA fee support.
        require(
            address(router.getLAToken()).code.length > 0, "Invalid LA token"
        );
        vm.startBroadcast();

        // Preserve the current owner, router, database manager and collector.
        QueryExecutor queryExecutor = new QueryExecutor(
            oldExecutor.owner(),
            address(router),
            oldExecutor.getDBManager(),
            payable(oldExecutor.getFeeCollector()),
            config
        );

        if (isDevEnv()) {
            router.setDefaultQueryExecutor(queryExecutor);
        } else {
            console.log(
                unicode"⚠️ Use the router owner multisig to set the new default QueryExecutor"
            );
        }

        vm.stopBroadcast();

        console.log(
            unicode"✅ QueryExecutor deployed successfully on chain %d: %s",
            block.chainid,
            address(queryExecutor)
        );
    }
}
