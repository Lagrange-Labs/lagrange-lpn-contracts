// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {LagrangeQueryRouter} from "./LagrangeQueryRouter.sol";
import {QueryExecutor} from "./QueryExecutor.sol";
import {DatabaseManager} from "./DatabaseManager.sol";
import {FeeCollector} from "./FeeCollector.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {LPNClientV2Example} from "./client/LPNClientV2Example.sol";

/// @title Deployer
/// @notice Deploys and configures the Lagrange protocol contracts
/// @dev This is a one-time use contract that sets up the initial protocol deployment
/// @dev This contract simplifies protocol deployment to a single transaction, rather
/// than a multi-step process with multiple transactions
contract Deployer {
    event ContractsDeployed(
        address routerProxy,
        address dbManagerProxy,
        address feeCollector,
        address queryExecutor,
        address testClient
    );

    /// @notice Reverts when a zero address is provided
    error ZeroAddress();

    /// @notice Deploys and configures the Lagrange protocol contracts
    /// @param engMultisig The engineering multisig address
    /// @param financeMultisig The finance multisig address
    /// @param laToken Token the router collects for proving
    /// @param provingPricePerBlock Initial price in LA wei per block
    constructor(
        address engMultisig,
        address financeMultisig,
        IERC20 laToken,
        uint96 provingPricePerBlock
    ) {
        if (engMultisig == address(0) || financeMultisig == address(0)) {
            revert ZeroAddress();
        }

        LagrangeQueryRouter routerImpl = new LagrangeQueryRouter(laToken);
        DatabaseManager dbManagerImpl = new DatabaseManager();

        // The router needs the executor address before it can be initialized.
        TransparentUpgradeableProxy routerProxy = new TransparentUpgradeableProxy(
            address(routerImpl), engMultisig, ""
        );

        TransparentUpgradeableProxy dbManagerProxy = new TransparentUpgradeableProxy(
            address(dbManagerImpl),
            engMultisig,
            abi.encodeWithSelector(
                DatabaseManager.initialize.selector, engMultisig
            )
        );

        FeeCollector feeCollector = new FeeCollector(financeMultisig);

        QueryExecutor queryExecutor = deployQueryExecutor(
            engMultisig,
            address(routerProxy),
            address(dbManagerProxy),
            payable(address(feeCollector)),
            getDefaultFeeParams(provingPricePerBlock)
        );

        // Initialize Router, sets default queryExecutor
        LagrangeQueryRouter(address(routerProxy))
            .initialize(engMultisig, queryExecutor);

        LPNClientV2Example lpnClientExample =
            new LPNClientV2Example(address(routerProxy));

        emit ContractsDeployed(
            address(routerProxy),
            address(dbManagerProxy),
            address(feeCollector),
            address(queryExecutor),
            address(lpnClientExample)
        );
    }

    /// @notice Deploys new QueryExecutor contract
    /// @param engMultisig The engineering multisig address that will own the contract
    /// @param routerProxy The address of the router proxy contract
    /// @param dbManagerProxy The address of the database manager proxy contract
    /// @param feeCollector The address of the fee collector contract
    /// @param config The configuration parameters for the query executor
    /// @return QueryExecutor A new QueryExecutor instance
    /// @dev This is separated into its own function so that it can be overridden for testing.
    function deployQueryExecutor(
        address engMultisig,
        address routerProxy,
        address dbManagerProxy,
        address payable feeCollector,
        QueryExecutor.Config memory config
    ) internal virtual returns (QueryExecutor) {
        return new QueryExecutor(
            engMultisig, routerProxy, dbManagerProxy, feeCollector, config
        );
    }

    /// @notice Gas reimbursement uses 150% of the base fee and 350k verification gas.
    /// @param provingPricePerBlock Initial price in LA wei per block
    /// @return Default executor configuration for a fresh deployment
    function getDefaultFeeParams(uint96 provingPricePerBlock)
        private
        pure
        returns (QueryExecutor.Config memory)
    {
        return QueryExecutor.Config({
            maxQueryRange: 50_000,
            baseFeePercentage: 150,
            verificationGas: 350_000,
            protocolFeePPT: 0,
            provingPricePerBlock: provingPricePerBlock,
            protocolFeeFixed: 0
        });
    }
}
