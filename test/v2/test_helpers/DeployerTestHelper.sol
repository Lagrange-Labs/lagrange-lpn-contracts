// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ANVIL} from "../../../src/utils/Constants.sol";
import {Deployer} from "../../../src/v2/Deployer.sol";
import {QueryExecutor} from "../../../src/v2/QueryExecutor.sol";
import {QueryExecutorTestHelper} from "./QueryExecutorTestHelper.sol";

/// @title DeployerTestHelper
/// @notice A test helper contract that deploys QueryExecutorTestHelper instead of QueryExecutor
/// @dev Restricted to Anvil because the test executor skips proof verification.
contract DeployerTestHelper is Deployer {
    constructor(
        address engMultisig,
        address financeMultisig,
        IERC20 laToken,
        uint96 provingPricePerBlock
    ) Deployer(engMultisig, financeMultisig, laToken, provingPricePerBlock) {
        if (block.chainid != ANVIL) {
            revert("DeployerTestHelper is only intended for use in tests");
        }
    }

    /// @inheritdoc Deployer
    /// @dev Deploys QueryExecutorTestHelper for integration tests.
    function deployQueryExecutor(
        address engMultisig,
        address routerProxy,
        address dbManagerProxy,
        address payable feeCollector,
        QueryExecutor.Config memory config
    ) internal override returns (QueryExecutor) {
        return new QueryExecutorTestHelper(
            engMultisig, routerProxy, dbManagerProxy, feeCollector, config
        );
    }
}
