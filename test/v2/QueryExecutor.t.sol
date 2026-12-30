// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {BaseTest} from "../BaseTest.t.sol";
import {
    QueryExecutorTestHelper
} from "./test_helpers/QueryExecutorTestHelper.sol";
import {QueryExecutor} from "../../src/v2/QueryExecutor.sol";
import {
    QueryOutput,
    QueryErrorCode
} from "../../src/v2/Groth16VerifierExtension.sol";
import {DatabaseManager} from "../../src/v2/DatabaseManager.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable2Step.sol";

contract QueryExecutorTest is BaseTest {
    QueryExecutorTestHelper public executor;
    address public owner;
    address public router;
    address public dbManager;
    address payable public feeCollector;
    address public stranger;
    address public client;

    bytes32 constant QUERY_HASH = keccak256("query");
    uint256 constant TEST_START_BLOCK = 1000;
    uint256 constant TEST_END_BLOCK = 2000;
    uint96 constant PRICE = 0.01 ether;
    uint256 constant RANGE = TEST_END_BLOCK - TEST_START_BLOCK + 1;
    uint256 constant PROVING_FEE = PRICE * RANGE;
    uint256 gasFee;

    bytes32[] PLACEHOLDERS;
    bytes32[] RESPONSE_DATA;

    uint32 public constant CALLBACK_GAS_LIMIT = 100_000;

    QueryExecutor.Config public config;

    function setUp() public {
        vm.chainId(1); // Ethereum mainnet

        owner = makeAddr("owner");
        router = makeAddr("router");
        dbManager = makeMock("dbManager");
        feeCollector = payable(makeAddr("feeCollector"));
        stranger = makeAddr("stranger");
        client = makeAddr("client");

        config = QueryExecutor.Config({
            maxQueryRange: 50_000,
            baseFeePercentage: 100,
            verificationGas: 0,
            protocolFeePPT: 0,
            provingPricePerBlock: PRICE,
            protocolFeeFixed: 0
        });

        vm.prank(owner);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );

        vm.deal(router, 1 ether);
        vm.deal(stranger, 1 ether);

        PLACEHOLDERS = [
            bytes32(uint256(123)), bytes32(uint256(987)), bytes32(uint256(999))
        ];

        RESPONSE_DATA =
            [bytes32(uint256(1)), bytes32(uint256(2)), bytes32(uint256(3))];

        // Fast-forward to ensure all queries in range are valid
        vm.roll(TEST_START_BLOCK + executor.getConfig().maxQueryRange + 100);

        // Mock the dbManager to return true for all queries
        vm.mockCall(
            address(dbManager),
            abi.encodeWithSelector(DatabaseManager.isQueryActive.selector),
            abi.encode(true)
        );

        // getFee() relies on the basefee, so we must set it to non-zero
        vm.fee(1 gwei);

        gasFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, RANGE);
    }

    function test_Constructor_SetsChainSpecificValues() public {
        // blockhash verification is enabled in tests
        assertTrue(executor.SUPPORTS_L1_BLOCKDATA());
        // Scroll mainnet
        imitateChain(534352);
        QueryExecutorTestHelper exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertFalse(exec.SUPPORTS_L1_BLOCKDATA());
        // Scroll testnet
        imitateChain(534351);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertFalse(exec.SUPPORTS_L1_BLOCKDATA());
        // Polygon zkEVM mainnet
        imitateChain(1101);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertFalse(exec.SUPPORTS_L1_BLOCKDATA());
        // Ethereum mainnet
        imitateChain(1);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
        // Ethereum Holesky testnet
        imitateChain(17000);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
        // Mantle mainnet
        imitateChain(5000);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
        // Mantle testnet
        imitateChain(5003);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
        // Base mainnet
        imitateChain(8453);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
        // Base sepolia
        imitateChain(84532);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
        // Anvil: a local L1
        imitateChain(31337);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
        // Local development chain: a local L1
        imitateChain(1337);
        exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        assertTrue(exec.SUPPORTS_L1_BLOCKDATA());
    }

    /// @notice On a local chain, a request is proven against the chain's own latest block,
    /// as on Ethereum, rather than getting the CANARY placeholder.
    function test_Request_LocalChain_UsesOwnBlocks() public {
        imitateChain(31337);
        QueryExecutorTestHelper exec = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        uint256 localGasFee = exec.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, RANGE);
        uint256 id = _requestAndCheckFees(exec, localGasFee, 1);
        QueryExecutor.QueryRequest memory request = exec.getRequest(id);
        assertEq(request.input.blockHash, blockhash(block.number - 1));
        assertNotEq(request.input.blockHash, bytes32(0));
    }

    function _requestAndCheckFees(
        QueryExecutorTestHelper exec,
        uint256 ethFee,
        uint256 nonce
    ) private returns (uint256 id) {
        // The relayer matches the emitted ID to the ID returned to the router.
        uint256 expectedId =
            uint256(keccak256(abi.encode(nonce, address(exec), block.chainid)));
        vm.expectEmit(address(exec));
        emit QueryExecutor.NewRequest(
            expectedId,
            QUERY_HASH,
            client,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_END_BLOCK,
            10,
            100,
            ethFee,
            block.number - 1,
            PROVING_FEE
        );

        uint256 provingFee;
        vm.prank(router);
        (id, provingFee) = exec.request{value: ethFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_END_BLOCK,
            10,
            100
        );

        assertEq(id, expectedId);
        assertEq(provingFee, PROVING_FEE);
    }

    function test_Request_Success() public {
        uint256 id = _requestAndCheckFees(executor, gasFee, 1);

        // Check request data
        QueryExecutor.QueryRequest memory request = executor.getRequest(id);
        assertEq(request.client, client);
        assertEq(request.callbackGasLimit, CALLBACK_GAS_LIMIT);
        assertEq(request.input.limit, 10);
        assertEq(request.input.offset, 100);
        assertEq(request.input.minBlockNumber, TEST_START_BLOCK);
        assertEq(request.input.maxBlockNumber, TEST_END_BLOCK);
        assertEq(request.input.blockHash, blockhash(block.number - 1));
        assertNotEq(request.input.blockHash, bytes32(0));
        assertEq(request.input.computationalHash, QUERY_HASH);
        assertEq(
            keccak256(abi.encode(request.input.userPlaceholders)),
            keccak256(abi.encode(PLACEHOLDERS))
        );

        // The executor forwards the ETH fee to the collector.
        assertEq(feeCollector.balance, gasFee);
        assertEq(address(executor).balance, 0);

        uint256 id2 = _requestAndCheckFees(executor, gasFee, 2);
        assertNotEq(id, id2);
    }

    function test_Request_RevertIf_NotCalledByRouter() public {
        vm.prank(stranger);
        vm.expectRevert(QueryExecutor.OnlyRouter.selector);
        executor.request{value: gasFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_END_BLOCK,
            0,
            0
        );
    }

    function test_Request_RevertIf_InsufficientFee() public {
        vm.prank(router);
        vm.expectRevert(QueryExecutor.InsufficientFee.selector);
        executor.request{value: 0}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_END_BLOCK,
            0,
            0
        );
    }

    function test_Request_RevertIf_InvalidRange() public {
        vm.prank(router);
        vm.expectRevert(QueryExecutor.QueryInvalidRange.selector);
        executor.request{value: gasFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_END_BLOCK,
            TEST_START_BLOCK,
            0,
            0
        );
    }

    function test_Request_RevertIf_ExceedsMaxRange() public {
        uint256 maxRange = executor.getConfig().maxQueryRange;
        vm.startPrank(router);

        // Max range + 1 should revert
        vm.expectRevert(QueryExecutor.QueryGreaterThanMaxRange.selector);
        executor.request{value: gasFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_START_BLOCK + maxRange,
            0,
            0
        );

        vm.stopPrank();
    }

    function test_Request_RevertIf_AfterLatestBlock() public {
        uint256 futureBlock = block.number + 1;
        vm.prank(router);
        vm.expectRevert(QueryExecutor.QueryAfterCurrentBlock.selector);
        executor.request{value: gasFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            futureBlock,
            0,
            0
        );
    }

    function test_InactiveQuery_RevertsOnQuotesAndRequest() public {
        vm.mockCall(
            dbManager,
            abi.encodeWithSelector(DatabaseManager.isQueryActive.selector),
            abi.encode(false)
        );

        vm.expectRevert(QueryExecutor.InvalidQuery.selector);
        executor.getProvingFee(QUERY_HASH, RANGE);
        vm.expectRevert(QueryExecutor.InvalidQuery.selector);
        executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, RANGE);

        vm.prank(router);
        vm.expectRevert(QueryExecutor.InvalidQuery.selector);
        executor.request{value: gasFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_END_BLOCK,
            0,
            0
        );
    }

    function test_Respond_Success() public {
        // Make request
        vm.startPrank(router);
        (uint256 id,) = executor.request{value: gasFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_END_BLOCK,
            0,
            0
        );

        // Verify request exists
        QueryExecutor.QueryRequest memory request = executor.getRequest(id);
        assertEq(request.client, client);

        // Expect NewResponse event
        vm.expectEmit(true, true, true, true);
        emit QueryExecutor.NewResponse(
            id,
            client,
            QueryOutput({
                totalMatchedRows: 0,
                rows: new bytes[](0),
                error: QueryErrorCode.NoError
            })
        );

        (address returnedClient, uint256 gasLimit,) =
            executor.respond(id, RESPONSE_DATA);
        assertEq(returnedClient, client);
        assertEq(gasLimit, CALLBACK_GAS_LIMIT);

        // Verify request was deleted
        request = executor.getRequest(id);
        assertEq(request.client, address(0));

        vm.stopPrank();
    }

    function test_Respond_RevertIf_NotCalledByRouter() public {
        vm.prank(router);
        (uint256 id,) = executor.request{value: gasFee}(
            client,
            QUERY_HASH,
            CALLBACK_GAS_LIMIT,
            PLACEHOLDERS,
            TEST_START_BLOCK,
            TEST_END_BLOCK,
            0,
            0
        );

        vm.prank(stranger);
        vm.expectRevert(QueryExecutor.OnlyRouter.selector);
        executor.respond(id, RESPONSE_DATA);
    }

    function test_SetConfig_Success() public {
        QueryExecutor.Config memory newConfig = QueryExecutor.Config({
            maxQueryRange: 50_000,
            baseFeePercentage: 999,
            verificationGas: 123_456,
            protocolFeePPT: 22,
            provingPricePerBlock: 9_876,
            protocolFeeFixed: 123
        });

        vm.prank(owner);
        executor.setConfig(newConfig);

        assertEq(abi.encode(executor.getConfig()), abi.encode(newConfig));
    }

    function test_SetConfig_RevertIf_NotOwner() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                Ownable.OwnableUnauthorizedAccount.selector, stranger
            )
        );
        vm.prank(stranger);
        executor.setConfig(config);
    }

    function test_GetFee_BaseFeePercentage_IncreasesFee_Success() public {
        uint256 oldFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertGt(oldFee, 0);

        // Increase baseFeePercentage
        QueryExecutor.Config memory newConfig = config;
        newConfig.baseFeePercentage = 200; // Double the percentage
        vm.prank(owner);
        executor.setConfig(newConfig);

        // Fee should double
        uint256 newFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertEq(newFee, oldFee * 2);
    }

    function test_GetFee_VerificationGas_IncreasesFee_Success() public {
        uint256 oldFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertGt(oldFee, 0);

        // Set verification gas
        QueryExecutor.Config memory newConfig = config;
        newConfig.verificationGas = uint24(CALLBACK_GAS_LIMIT); // this should double the price
        vm.prank(owner);
        executor.setConfig(newConfig);

        // Fee should double
        uint256 newFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertEq(newFee, oldFee * 2);
    }

    function test_GetFee_ProtocolFeePPT_IncreasesFee_Success() public {
        uint256 oldFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertGt(oldFee, 0);

        // Set protocol fee PPT to 100 (10%)
        QueryExecutor.Config memory newConfig = config;
        newConfig.protocolFeePPT = 100;
        vm.prank(owner);
        executor.setConfig(newConfig);

        // Fee should increase by 10%
        uint256 newFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertEq(newFee, (oldFee * 11) / 10);
    }

    function test_GetFee_IgnoresProvingPriceAndRange() public {
        assertEq(gasFee, 1 gwei * uint256(CALLBACK_GAS_LIMIT));
        config.provingPricePerBlock = type(uint96).max;
        vm.prank(owner);
        executor.setConfig(config);

        assertEq(executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 1), gasFee);
        assertEq(
            executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 50_000), gasFee
        );
    }

    function testFuzz_GetProvingFee_LAWeiPerBlock(uint96 price, uint24 range)
        public
    {
        config.provingPricePerBlock = price;
        config.protocolFeePPT = 100;
        config.protocolFeeFixed = 1234;
        vm.prank(owner);
        executor.setConfig(config);

        assertEq(
            executor.getProvingFee(QUERY_HASH, range), uint256(price) * range
        );
    }

    function test_GetFee_RoundsGasBeforeProtocolFee() public {
        // Preserve the legacy ETH rounding even when both divisions have remainders.
        vm.fee(1);
        config.baseFeePercentage = 150;
        config.protocolFeePPT = 200;
        config.protocolFeeFixed = 7;
        vm.prank(owner);
        executor.setConfig(config);
        // floor(3 * 150 / 100) = 4, then floor(4 * 1200 / 1000) + 7 = 11.
        assertEq(executor.getFee(QUERY_HASH, 3, 100), 11);
    }

    function test_GetFee_ProtocolFeeFixed_IncreasesFee_Success() public {
        uint256 oldFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertGt(oldFee, 0);

        // Set fixed protocol fee
        QueryExecutor.Config memory newConfig = config;
        newConfig.protocolFeeFixed = 1234;
        vm.prank(owner);
        executor.setConfig(newConfig);

        // Fee should increase by fixed amount
        uint256 newFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertEq(newFee, oldFee + 1234);
    }

    function test_GetFee_CallbackGasLimit_IncreasesFee_Success() public view {
        uint256 oldFee = executor.getFee(QUERY_HASH, CALLBACK_GAS_LIMIT, 100);
        assertGt(oldFee, 0);

        // Fee should double
        uint256 newFee =
            executor.getFee(QUERY_HASH, 2 * CALLBACK_GAS_LIMIT, 100);
        assertEq(newFee, oldFee * 2);
    }

    function test_VerifyBlockhash_Success() public {
        // Ethereum mainnet
        imitateChain(1);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        vm.expectRevert(QueryExecutor.BlockhashMismatch.selector);
        executor.verifyBlockhash(randomBytes32(), randomBytes32());
        // Scroll mainnet
        imitateChain(534352);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        executor.verifyBlockhash(randomBytes32(), randomBytes32()); // should not revert
        // Scroll testnet
        imitateChain(534351);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        executor.verifyBlockhash(randomBytes32(), randomBytes32()); // should not revert
        // Polygon zkEVM mainnet
        imitateChain(1101);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        executor.verifyBlockhash(randomBytes32(), randomBytes32()); // should not revert
        // Ethereum Holesky testnet
        imitateChain(17000);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        vm.expectRevert(QueryExecutor.BlockhashMismatch.selector);
        executor.verifyBlockhash(randomBytes32(), randomBytes32());
        // Mantle mainnet
        imitateChain(5000);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        vm.expectRevert(QueryExecutor.BlockhashMismatch.selector);
        executor.verifyBlockhash(randomBytes32(), randomBytes32());
        // Mantle testnet
        imitateChain(5003);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        vm.expectRevert(QueryExecutor.BlockhashMismatch.selector);
        executor.verifyBlockhash(randomBytes32(), randomBytes32());
        // Base mainnet
        imitateChain(8453);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        vm.expectRevert(QueryExecutor.BlockhashMismatch.selector);
        executor.verifyBlockhash(randomBytes32(), randomBytes32());
        // Base sepolia
        imitateChain(84532);
        executor = new QueryExecutorTestHelper(
            owner, router, dbManager, feeCollector, config
        );
        vm.expectRevert(QueryExecutor.BlockhashMismatch.selector);
        executor.verifyBlockhash(randomBytes32(), randomBytes32());
    }
}
