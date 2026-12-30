// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MainnetFeeUpgrade} from "../../script/UpgradeLPNV2Fees.s.sol";
import {MAINNET_LA} from "../../script/QueryFeeConfig.sol";
import {
    getProxyImplementation,
    getProxyAdmin
} from "../../script/utils/Proxy.sol";
import {IDatabaseManager} from "../../src/v2/interfaces/IDatabaseManager.sol";
import {LagrangeQueryRouter} from "../../src/v2/LagrangeQueryRouter.sol";
import {QueryExecutor} from "../../src/v2/QueryExecutor.sol";
import {FeeCollector} from "../../src/v2/FeeCollector.sol";

/// @dev Additional LA token calls and revert data used by the fork test.
interface IMainnetLA is IERC20 {
    error UserIsBlocked(address account);

    function mint(address to, uint256 amount) external;
    function blockUser(address account) external;
    function isBlocked(address account) external view returns (bool);
}

/// @dev Uses the live router, token and collector on a local mainnet fork only.
contract QueryFeesUpgradeForkTest is Test, MainnetFeeUpgrade {
    address constant TOKEN_ADMIN = 0x2336Af8d44d7EF6f72E37F28c9D5BB9A926A1cF6;
    bytes32 constant QUERY_HASH = keccak256("fee test");
    uint96 constant TEST_PRICE = 0.01 ether;
    IMainnetLA constant TOKEN = IMainnetLA(MAINNET_LA);
    LagrangeQueryRouter constant ROUTER_PROXY = LagrangeQueryRouter(ROUTER);

    function test_MainnetUpgradeAndPayment() public {
        string memory rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) vm.skip(true);
        vm.createSelectFork(rpc);
        _checkCurrentDeployment();
        address dbImpl = getProxyImplementation(DB_MANAGER);
        address tokenImpl = getProxyImplementation(MAINNET_LA);
        (LagrangeQueryRouter implementation, QueryExecutor executor) = _newContracts(
            QueryExecutor.Config({
                protocolFeePPT: 0,
                baseFeePercentage: 150,
                verificationGas: 350_000,
                protocolFeeFixed: 0,
                maxQueryRange: 50_000,
                provingPricePerBlock: 0
            })
        );

        _executeBatch(_safeBatch(_safeCalls(implementation, executor)));

        assertEq(getProxyImplementation(ROUTER), address(implementation));
        assertEq(getProxyAdmin(ROUTER), ADMIN);
        assertEq(ROUTER_PROXY.owner(), ENG_SAFE);
        assertEq(address(ROUTER_PROXY.getLAToken()), MAINNET_LA);
        assertEq(
            address(ROUTER_PROXY.getDefaultQueryExecutor()), address(executor)
        );
        address[] memory enabled = ROUTER_PROXY.getEnabledExecutors();
        assertEq(enabled.length, 1);
        assertEq(enabled[0], address(executor));
        assertEq(executor.getRouter(), ROUTER);
        assertEq(executor.getDBManager(), DB_MANAGER);
        assertEq(executor.getFeeCollector(), COLLECTOR);
        assertEq(getProxyImplementation(DB_MANAGER), dbImpl);
        assertEq(getProxyImplementation(MAINNET_LA), tokenImpl);

        QueryExecutor.Config memory config = executor.getConfig();
        assertEq(config.provingPricePerBlock, 0);
        config.provingPricePerBlock = TEST_PRICE;
        vm.prank(ENG_SAFE);
        executor.setConfig(config);

        _checkPayment(executor);
    }

    function _executeBatch(string memory batch) private {
        assertEq(vm.parseJsonString(batch, ".chainId"), "1");
        assertEq(
            vm.parseJsonAddress(batch, ".meta.createdFromSafeAddress"), ENG_SAFE
        );
        for (uint256 i; i < 3; ++i) {
            string memory key =
                string.concat(".transactions[", vm.toString(i), "].");
            address target =
                vm.parseJsonAddress(batch, string.concat(key, "to"));
            bytes memory data =
                vm.parseJsonBytes(batch, string.concat(key, "data"));
            assertEq(
                vm.parseJsonString(batch, string.concat(key, "value")), "0"
            );
            assertEq(target, i == 0 ? ADMIN : ROUTER);
            vm.prank(ENG_SAFE);
            (bool ok,) = target.call(data);
            require(ok, "Safe call failed");
        }
    }

    function _checkPayment(QueryExecutor executor) private {
        vm.mockCall(
            DB_MANAGER,
            abi.encodeCall(IDatabaseManager.isQueryActive, (QUERY_HASH)),
            abi.encode(true)
        );
        uint256 fee = ROUTER_PROXY.getProvingFee(QUERY_HASH, 3);
        assertEq(fee, 3 * TEST_PRICE);
        uint256 gasFee = ROUTER_PROXY.getFee(QUERY_HASH, 100_000, 3);
        uint256 initial = TOKEN.balanceOf(COLLECTOR);
        uint256 initialETH = COLLECTOR.balance;
        address payer = makeAddr("payer");
        vm.deal(payer, gasFee * 2);
        vm.prank(TOKEN_ADMIN);
        TOKEN.mint(payer, fee * 2);
        vm.prank(payer);
        TOKEN.approve(ROUTER, fee);

        vm.prank(payer);
        uint256 id = _request(gasFee);
        assertEq(executor.getRequest(id).client, payer);
        assertEq(COLLECTOR.balance, initialETH + gasFee);
        assertEq(TOKEN.balanceOf(COLLECTOR), initial + fee);
        assertEq(TOKEN.balanceOf(payer), fee);
        assertEq(TOKEN.allowance(payer, ROUTER), 0);

        vm.prank(payer);
        TOKEN.approve(ROUTER, fee);
        vm.prank(TOKEN_ADMIN);
        TOKEN.blockUser(payer);
        assertTrue(TOKEN.isBlocked(payer));
        vm.expectRevert(
            abi.encodeWithSelector(IMainnetLA.UserIsBlocked.selector, payer)
        );
        vm.prank(payer);
        _request(gasFee);
        assertEq(COLLECTOR.balance, initialETH + gasFee);
        assertEq(TOKEN.balanceOf(COLLECTOR), initial + fee);

        uint256 beforeWithdrawal = TOKEN.balanceOf(ENG_SAFE);
        vm.prank(ENG_SAFE);
        FeeCollector(payable(COLLECTOR)).withdrawERC20(MAINNET_LA, ENG_SAFE);
        assertEq(TOKEN.balanceOf(COLLECTOR), 0);
        assertEq(TOKEN.balanceOf(ENG_SAFE), beforeWithdrawal + initial + fee);
    }

    function _request(uint256 gasFee) private returns (uint256) {
        return ROUTER_PROXY.request{value: gasFee}(
            QUERY_HASH,
            100_000,
            new bytes32[](0),
            block.number - 3,
            block.number - 1
        );
    }
}
