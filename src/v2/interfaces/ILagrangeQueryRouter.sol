// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title ILagrangeQueryRouter
/// @notice Interface for the Lagrange Query Router
interface ILagrangeQueryRouter {
    /// @notice Returns the token that callers approve for proving fees
    /// @return The LA token
    function getLAToken() external view returns (IERC20);

    /// @notice Returns the default executor's ETH fee, including protocol fees
    /// @param queryHash The hash of the query
    /// @param callbackGasLimit The gas limit for the callback
    /// @param blockRange Retained for compatibility. Gas pricing ignores it.
    /// @return The amount in ETH wei
    function getFee(
        bytes32 queryHash,
        uint256 callbackGasLimit,
        uint256 blockRange
    ) external view returns (uint256);

    /// @notice Returns the proving fee for the default executor
    /// @param queryHash The hash of the query
    /// @param blockRange The inclusive number of blocks in the query
    /// @return The amount in LA wei
    function getProvingFee(bytes32 queryHash, uint256 blockRange)
        external
        view
        returns (uint256);

    /// @notice Makes an aggregation query request to the default QueryExecutor
    /// @param queryHash The hash of the query to execute
    /// @param callbackGasLimit The gas limit for the callback
    /// @param placeholders The placeholder values for the query
    /// @param startBlock The starting block number for the query range
    /// @param endBlock The ending block number for the query range
    /// @return requestId The ID of the request
    function request(
        bytes32 queryHash,
        uint256 callbackGasLimit,
        bytes32[] calldata placeholders,
        uint256 startBlock,
        uint256 endBlock
    ) external payable returns (uint256);

    /// @notice Makes a query request to the default QueryExecutor
    /// @param queryHash The hash of the query to execute
    /// @param callbackGasLimit The gas limit for the callback
    /// @param placeholders The placeholder values for the query
    /// @param startBlock The starting block number for the query range
    /// @param endBlock The ending block number for the query range
    /// @param limit The maximum number of rows to return
    /// @param offset The number of rows to skip
    /// @return requestId The ID of the request
    function request(
        bytes32 queryHash,
        uint256 callbackGasLimit,
        bytes32[] calldata placeholders,
        uint256 startBlock,
        uint256 endBlock,
        uint256 limit,
        uint256 offset
    ) external payable returns (uint256);
}
