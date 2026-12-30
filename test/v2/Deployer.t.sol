// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {TestERC20} from "../../src/mocks/TestERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {readProvingPrice} from "../../script/QueryFeeConfig.sol";
import {BaseTest} from "../BaseTest.t.sol";
import {Deployer} from "../../src/v2/Deployer.sol";
import {LagrangeQueryRouter} from "../../src/v2/LagrangeQueryRouter.sol";
import {DatabaseManager} from "../../src/v2/DatabaseManager.sol";
import {QueryExecutor} from "../../src/v2/QueryExecutor.sol";
import {FeeCollector} from "../../src/v2/FeeCollector.sol";
import {LPNClientV2Example} from "../../src/v2/client/LPNClientV2Example.sol";
import {isInitialized, getProxyAdminOwner} from "../../script/utils/Proxy.sol";
import {Vm} from "forge-std/Vm.sol";

contract DeployerTest is BaseTest {
    uint96 constant PRICE = 0.01 ether;
    TestERC20 public token;

    // Core protocol contracts
    LagrangeQueryRouter public router;
    DatabaseManager public dbManager;
    QueryExecutor public queryExecutor;
    FeeCollector public feeCollector;
    LPNClientV2Example private testClient;

    // Test accounts
    address public engMultisig;
    address public financeMultisig;

    function setUp() public {
        // Setup test accounts
        engMultisig = makeAddr("engMultisig");
        financeMultisig = makeAddr("financeMultisig");

        token = new TestERC20();
        vm.recordLogs();

        // Deploy all contracts using Deployer
        new Deployer(engMultisig, financeMultisig, token, PRICE);

        // Get the last emitted event
        Vm.Log[] memory entries = vm.getRecordedLogs();
        Vm.Log memory lastEntry = entries[entries.length - 1];

        // Parse emitted addresses from event
        (
            address routerProxy,
            address dbManagerProxy,
            address feeCollectorAddr,
            address queryExecutorAddr,
            address testClientAddr
        ) = abi.decode(
            lastEntry.data, (address, address, address, address, address)
        );

        // Get contract instances from emitted addresses
        router = LagrangeQueryRouter(routerProxy);
        dbManager = DatabaseManager(dbManagerProxy);
        queryExecutor = QueryExecutor(queryExecutorAddr);
        feeCollector = FeeCollector(payable(feeCollectorAddr));
        testClient = LPNClientV2Example(testClientAddr);
    }

    /// @notice this tests that the Deployment tx configures the contracts correctly
    function test_Deployer() public view {
        // Assert all contracts are owned by appropriate multisigs
        assertEq(router.owner(), engMultisig);
        assertTrue(dbManager.hasRole(keccak256("OWNER_ROLE"), engMultisig));
        assertEq(queryExecutor.owner(), engMultisig);
        assertEq(feeCollector.owner(), financeMultisig);
        // Assert contracts are initialized
        assertTrue(isInitialized(address(router)));
        assertTrue(isInitialized(address(dbManager)));
        assertEq(address(router.getLAToken()), address(token));
        assertEq(queryExecutor.getConfig().provingPricePerBlock, PRICE);
        // Assert contracts point to each other
        assertEq(
            address(router.getDefaultQueryExecutor()), address(queryExecutor)
        );
        assertEq(address(queryExecutor.getRouter()), address(router));
        assertEq(address(queryExecutor.getDBManager()), address(dbManager));
        assertEq(
            address(queryExecutor.getFeeCollector()), address(feeCollector)
        );
        // Assert proxy admins belong to eng multisig
        assertEq(getProxyAdminOwner(address(router)), engMultisig);
        assertEq(getProxyAdminOwner(address(dbManager)), engMultisig);
        // Assert test client points to router
        assertEq(address(testClient.lpnRouter()), address(router));
    }

    function test_Deployer_RevertsOnZeroEngMultisig() public {
        // Should revert when engineering multisig is zero address
        vm.expectRevert(Deployer.ZeroAddress.selector);
        new Deployer(address(0), financeMultisig, token, PRICE);
    }

    function test_Deployer_RevertsOnZeroFinanceMultisig() public {
        // Should revert when finance multisig is zero address
        vm.expectRevert(Deployer.ZeroAddress.selector);
        new Deployer(engMultisig, address(0), token, PRICE);
    }
}

contract QueryFeeConfigTest is BaseTest {
    function readPrice() external view returns (uint96) {
        return readProvingPrice();
    }

    function test_PriceAllowsExplicitZeroAndRejectsOverflow() public {
        string memory key = "PROVING_PRICE_PER_BLOCK";
        vm.setEnv(key, "0");
        assertEq(readProvingPrice(), 0);
        vm.setEnv(key, vm.toString(type(uint96).max));
        assertEq(readProvingPrice(), type(uint96).max);

        uint256 overflow = uint256(type(uint96).max) + 1;
        vm.setEnv(key, vm.toString(overflow));
        vm.expectRevert(
            abi.encodeWithSelector(
                SafeCast.SafeCastOverflowedUintDowncast.selector,
                uint8(96),
                overflow
            )
        );
        this.readPrice();
    }
}
