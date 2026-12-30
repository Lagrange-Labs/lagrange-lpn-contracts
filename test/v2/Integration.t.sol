// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {
    IERC20Errors
} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {TestERC20} from "../../src/mocks/TestERC20.sol";
import {BaseTest} from "../BaseTest.t.sol";
import {DeployerTestHelper} from "./test_helpers/DeployerTestHelper.sol";
import {LagrangeQueryRouter} from "../../src/v2/LagrangeQueryRouter.sol";
import {DatabaseManager} from "../../src/v2/DatabaseManager.sol";
import {QueryExecutor} from "../../src/v2/QueryExecutor.sol";
import {FeeCollector} from "../../src/v2/FeeCollector.sol";
import {LPNClientV2Example} from "../../src/v2/client/LPNClientV2Example.sol";
import {
    QueryOutput,
    QueryErrorCode
} from "../../src/v2/Groth16VerifierExtension.sol";
import {Vm} from "forge-std/Vm.sol";

/// @dev This test is used to test the E2E integration of the contracts
contract IntegrationTest is BaseTest {
    uint96 constant PRICE = 0.01 ether;
    TestERC20 public token;

    // Core protocol contracts
    LagrangeQueryRouter public router;
    DatabaseManager public dbManager;
    QueryExecutor public queryExecutor;
    FeeCollector public feeCollector;
    LPNClientV2Example public client;

    // Test accounts
    address public engMultisig;
    address public financeMultisig;
    address public stranger;

    // Test data
    bytes32 public constant TABLE_ID = keccak256("test_table");
    string public constant TEST_SQL = "SELECT * FROM test_table";
    bytes32 public constant QUERY_HASH = keccak256(bytes(TEST_SQL));
    bytes32[] public PLACEHOLDERS;
    uint256 public constant START_BLOCK = 1000;
    uint256 public constant END_BLOCK = 2000;
    uint256 public constant RANGE = END_BLOCK - START_BLOCK + 1;
    uint256 public constant PROVING_FEE = PRICE * RANGE;
    uint256 public gasFee;
    QueryOutput public EXPECTED_OUTPUT;
    bytes32[] public RESPONSE_DATA;

    uint32 public constant CALLBACK_GAS_LIMIT = 100_000;

    function setUp() public {
        // Setup test accounts
        engMultisig = makeAddr("engMultisig");
        financeMultisig = makeAddr("financeMultisig");
        stranger = makeAddr("stranger");

        token = new TestERC20();
        vm.recordLogs();

        // Use the test executor to skip proof verification.
        new DeployerTestHelper(engMultisig, financeMultisig, token, PRICE);

        // Get the last emitted event
        Vm.Log[] memory entries = vm.getRecordedLogs();
        Vm.Log memory lastEntry = entries[entries.length - 1];

        // Parse emitted addresses from event
        (
            address routerProxy,
            address dbManagerProxy,
            address feeCollectorAddr,
            address queryExecutorAddr,
            address clientAddr
        ) = abi.decode(
            lastEntry.data, (address, address, address, address, address)
        );

        // Get contract instances from emitted addresses
        router = LagrangeQueryRouter(routerProxy);
        dbManager = DatabaseManager(dbManagerProxy);
        queryExecutor = QueryExecutor(queryExecutorAddr);
        feeCollector = FeeCollector(payable(feeCollectorAddr));
        client = LPNClientV2Example(clientAddr);
        // Setup test data
        PLACEHOLDERS = new bytes32[](2);
        PLACEHOLDERS[0] = bytes32(uint256(1));
        PLACEHOLDERS[1] = bytes32(uint256(2));
        EXPECTED_OUTPUT = QueryOutput({
            totalMatchedRows: 0,
            rows: new bytes[](0),
            error: QueryErrorCode.NoError
        });
        RESPONSE_DATA.push(bytes32(uint256(42)));
        // Register table in DatabaseManager
        vm.prank(engMultisig);
        dbManager.registerTable(TABLE_ID);

        // Register query
        vm.prank(stranger);
        router.registerQuery(QUERY_HASH, TABLE_ID, TEST_SQL);

        // Local chains use their own previous block as the proof block.
        vm.roll(END_BLOCK + 1);
        vm.fee(1 gwei);
        gasFee = router.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, RANGE);
        vm.deal(stranger, 1 ether);
        token.mint(stranger, PROVING_FEE);
    }

    function test_ContractIntegration() public {
        assertEq(router.getProvingFee(QUERY_HASH, RANGE), PROVING_FEE);
        vm.startPrank(stranger);
        token.approve(address(client), PROVING_FEE);

        // Assert fee collector balance is 0
        assertEq(address(feeCollector).balance, 0);

        // Expect fee collector to receive gasFee
        vm.expectEmit();
        emit FeeCollector.NativeReceived(address(queryExecutor), gasFee);

        // Make request from client
        uint256 requestId = client.request{value: gasFee}(
            QUERY_HASH,
            uint256(CALLBACK_GAS_LIMIT),
            PLACEHOLDERS,
            START_BLOCK,
            END_BLOCK
        );

        vm.stopPrank();
        assertEq(queryExecutor.getRequest(requestId).client, address(client));
        assertEq(token.balanceOf(stranger), 0);
        assertEq(token.balanceOf(address(client)), 0);
        assertEq(token.balanceOf(address(router)), 0);
        assertEq(token.balanceOf(address(feeCollector)), PROVING_FEE);
        assertEq(token.allowance(address(client), address(router)), 0);
        assertEq(address(feeCollector).balance, gasFee);

        // The router catches callback failures, so check the client's event.
        vm.expectEmit(address(client));
        emit LPNClientV2Example.NewResponse(requestId, EXPECTED_OUTPUT);
        router.respond(requestId, queryExecutor, RESPONSE_DATA);

        // Withdraw fee collector balance
        vm.prank(financeMultisig);
        feeCollector.withdrawNative(financeMultisig);
        assertEq(financeMultisig.balance, gasFee);
        vm.prank(financeMultisig);
        feeCollector.withdrawERC20(address(token), financeMultisig);
        assertEq(token.balanceOf(financeMultisig), PROVING_FEE);
    }

    function test_Client_RejectsIncorrectGasFeeBeforePullingLA() public {
        vm.startPrank(stranger);
        token.approve(address(client), PROVING_FEE);
        vm.expectCall(
            address(token),
            abi.encodeWithSelector(token.transferFrom.selector),
            0
        );
        vm.expectRevert(LPNClientV2Example.IncorrectGasFee.selector);
        client.request{value: gasFee - 1}(
            QUERY_HASH, CALLBACK_GAS_LIMIT, PLACEHOLDERS, START_BLOCK, END_BLOCK
        );
        vm.expectRevert(LPNClientV2Example.IncorrectGasFee.selector);
        client.request{value: gasFee + 1}(
            QUERY_HASH, CALLBACK_GAS_LIMIT, PLACEHOLDERS, START_BLOCK, END_BLOCK
        );
        vm.stopPrank();
        assertEq(token.balanceOf(stranger), PROVING_FEE);
        assertEq(address(client).balance, 0);
    }

    function test_Request_SingleBlockChargesExactlyOneUnit() public {
        vm.startPrank(stranger);
        token.approve(address(router), PRICE);
        _request(gasFee, END_BLOCK, END_BLOCK);
        vm.stopPrank();
        assertEq(token.balanceOf(address(feeCollector)), PRICE);
        assertEq(token.balanceOf(stranger), PROVING_FEE - PRICE);
    }

    function test_Request_InsufficientETHLeavesLAUntouched() public {
        vm.startPrank(stranger);
        token.approve(address(router), PROVING_FEE);
        vm.expectRevert(QueryExecutor.InsufficientFee.selector);
        _request(gasFee - 1, START_BLOCK, END_BLOCK);
        vm.stopPrank();

        assertEq(token.balanceOf(stranger), PROVING_FEE);
        assertEq(token.allowance(stranger, address(router)), PROVING_FEE);
        assertEq(address(feeCollector).balance, 0);
    }

    function test_Request_RevertIf_NoApproval() public {
        _assertRequestRollsBack(0);
    }

    function test_Request_RevertIf_ShortApproval() public {
        _assertRequestRollsBack(PROVING_FEE - 1);
    }

    function _assertRequestRollsBack(uint256 allowance) private {
        uint256 firstId = uint256(
            keccak256(
                abi.encode(uint256(1), address(queryExecutor), block.chainid)
            )
        );
        vm.startPrank(stranger);
        if (allowance != 0) token.approve(address(router), allowance);
        vm.expectRevert(
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientAllowance.selector,
                address(router),
                allowance,
                PROVING_FEE
            )
        );
        _request(gasFee, START_BLOCK, END_BLOCK);
        assertEq(queryExecutor.getRequest(firstId).client, address(0));
        assertEq(address(feeCollector).balance, 0);
        assertEq(token.balanceOf(address(feeCollector)), 0);
        assertEq(token.balanceOf(stranger), PROVING_FEE);
        assertEq(token.allowance(stranger, address(router)), allowance);

        token.approve(address(router), PROVING_FEE);
        assertEq(_request(gasFee, START_BLOCK, END_BLOCK), firstId);
        vm.stopPrank();
    }

    function test_Request_ApprovalSurvivesExecutorReplacement() public {
        vm.prank(stranger);
        token.approve(address(router), PROVING_FEE);

        QueryExecutor replacement = new QueryExecutor(
            engMultisig,
            address(router),
            address(dbManager),
            payable(address(feeCollector)),
            queryExecutor.getConfig()
        );
        vm.prank(engMultisig);
        router.setDefaultQueryExecutor(replacement);

        vm.prank(stranger);
        uint256 id = router.request{value: gasFee}(
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            START_BLOCK,
            END_BLOCK,
            10,
            1
        );
        assertEq(replacement.getRequest(id).client, stranger);
        assertEq(queryExecutor.getRequest(id).client, address(0));
        assertEq(token.balanceOf(address(feeCollector)), PROVING_FEE);
        assertEq(token.allowance(stranger, address(router)), 0);
    }

    function test_Request_ZeroPriceAndSingleBlock() public {
        assertEq(router.getProvingFee(QUERY_HASH, 1), PRICE);
        QueryExecutor.Config memory config = queryExecutor.getConfig();
        config.provingPricePerBlock = 0;
        vm.prank(engMultisig);
        queryExecutor.setConfig(config);
        assertEq(router.getProvingFee(QUERY_HASH, 1), 0);
        vm.prank(stranger);
        uint256 id = _request(gasFee, START_BLOCK, START_BLOCK);
        assertEq(queryExecutor.getRequest(id).client, stranger);
        assertEq(token.balanceOf(address(feeCollector)), 0);
        assertEq(address(feeCollector).balance, gasFee);
    }

    function _request(uint256 value, uint256 startBlock, uint256 endBlock)
        private
        returns (uint256)
    {
        return router.request{value: value}(
            QUERY_HASH, CALLBACK_GAS_LIMIT, PLACEHOLDERS, startBlock, endBlock
        );
    }
}
