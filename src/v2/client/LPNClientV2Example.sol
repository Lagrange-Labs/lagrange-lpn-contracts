// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    SafeERC20
} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {QueryOutput} from "../Groth16VerifierExtension.sol";
import {ILagrangeQueryRouter} from "../interfaces/ILagrangeQueryRouter.sol";
import {ILPNClient} from "../interfaces/ILPNClient.sol";

error CallbackNotAuthorized();

/// @title LPN Client V2 Example
/// @notice Example client that collects LA proving fees, forwards ETH to the
/// router and receives verified query results via a callback.
/// @dev Callers must approve this client for any nonzero LA proving fee and
/// send the exact ETH fee at execution time. A change in the block base fee
/// can invalidate an earlier ETH quote and cause the request to revert.
contract LPNClientV2Example is ILPNClient {
    using SafeERC20 for IERC20;

    error IncorrectGasFee();

    ILagrangeQueryRouter private immutable LPN_ROUTER;

    event NewResponse(uint256 requestId, QueryOutput result);

    /// @notice Modifier to ensure only the Lagrange Query Router can call the callback.
    modifier onlyLagrangeRouter() {
        if (msg.sender != address(LPN_ROUTER)) {
            revert CallbackNotAuthorized();
        }
        _;
    }

    /// @notice Initializes the client with the Lagrange Query Router.
    /// @param router The address of the `ILagrangeQueryRouter` that will process
    /// requests and invoke callbacks.
    constructor(address router) {
        LPN_ROUTER = ILagrangeQueryRouter(router);
    }

    /// @notice Returns the router that processes this client's requests.
    /// @return The configured Lagrange Query Router.
    function lpnRouter() external view returns (ILagrangeQueryRouter) {
        return LPN_ROUTER;
    }

    /// @notice Callback invoked by the Lagrange Query Router with the query result.
    /// @dev Only callable by the configured router.
    /// @param requestId The unique identifier of the original request.
    /// @param result The verified query output produced by LPN.
    function lpnCallback(uint256 requestId, QueryOutput calldata result)
        external
        onlyLagrangeRouter
    {
        emit NewResponse(requestId, result);
    }

    /// @notice Submits a query to the Lagrange Query Router.
    /// @param queryHash The unique hash identifying the query template.
    /// @param callbackGasLimit The gas limit to forward to the `lpnCallback` execution.
    /// @param placeholders Values to substitute for placeholder variables in the query.
    /// @param startBlock The inclusive starting block for the query's block range.
    /// @param endBlock The inclusive ending block for the query's block range.
    /// @return requestId The identifier assigned to the created request.
    function request(
        bytes32 queryHash,
        uint256 callbackGasLimit,
        bytes32[] calldata placeholders,
        uint256 startBlock,
        uint256 endBlock
    ) external payable returns (uint256) {
        return request(
            queryHash,
            callbackGasLimit,
            placeholders,
            startBlock,
            endBlock,
            0,
            0
        );
    }

    /// @notice Submits a paginated query to the Lagrange Query Router.
    /// @param queryHash The unique hash identifying the query template.
    /// @param callbackGasLimit The gas limit to forward to the `lpnCallback` execution.
    /// @param placeholders Values to substitute for placeholder variables in the query.
    /// @param startBlock The inclusive starting block for the query's block range.
    /// @param endBlock The inclusive ending block for the query's block range.
    /// @param limit The maximum number of results to return.
    /// @param offset The number of results to skip from the beginning.
    /// @return requestId The identifier assigned to the created request.
    function request(
        bytes32 queryHash,
        uint256 callbackGasLimit,
        bytes32[] calldata placeholders,
        uint256 startBlock,
        uint256 endBlock,
        uint256 limit,
        uint256 offset
    ) public payable returns (uint256) {
        uint256 blockRange = endBlock - startBlock + 1;
        uint256 gasFee =
            LPN_ROUTER.getFee(queryHash, callbackGasLimit, blockRange);
        if (msg.value != gasFee) revert IncorrectGasFee();

        // The user approves this client. The client is the router's payer.
        uint256 provingFee = LPN_ROUTER.getProvingFee(queryHash, blockRange);
        if (provingFee != 0) {
            IERC20 token = LPN_ROUTER.getLAToken();
            token.safeTransferFrom(msg.sender, address(this), provingFee);
            // Limit the router's approval to this request's exact fee.
            token.forceApprove(address(LPN_ROUTER), provingFee);
        }

        return LPN_ROUTER.request{value: msg.value}(
            queryHash,
            callbackGasLimit,
            placeholders,
            startBlock,
            endBlock,
            limit,
            offset
        );
    }
}
