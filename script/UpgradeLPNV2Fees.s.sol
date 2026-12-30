// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    ProxyAdmin
} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";
import {
    ITransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {
    getProxyAdmin,
    getProxyImplementation,
    vm as cheats
} from "./utils/Proxy.sol";
import {ETH_MAINNET} from "../src/utils/Constants.sol";
import {LagrangeQueryRouter} from "../src/v2/LagrangeQueryRouter.sol";
import {QueryExecutor} from "../src/v2/QueryExecutor.sol";
import {FeeCollector} from "../src/v2/FeeCollector.sol";
import {MAINNET_LA, readExecutorConfig} from "./QueryFeeConfig.sol";

/// @dev Shared by the one-time mainnet upgrade script and its fork rehearsal.
abstract contract MainnetFeeUpgrade {
    address internal constant ENG_SAFE =
        0xE7cdA508FEB53713fB7C69bb891530C924980366;
    address internal constant ROUTER =
        0x71603e681E57Fd011BE1e47918864a68A286c4ed;
    address internal constant ADMIN =
        0xb63662C5fb28CAB44E37D2dCE151badB312C224D;
    address internal constant OLD_IMPL =
        0xdb87a259a196A45D45380951DCF9853C09DE51DB;
    address internal constant OLD_EXECUTOR =
        0x751181B0C53EA15A18393472A7d08ad7D06aA802;
    address internal constant DB_MANAGER =
        0x60302F152dbe465bcDCfcE7Ed41Ca565f6a201Ad;
    address internal constant COLLECTOR =
        0xc76B2FB42bB8f8367c1F866d49dC01340BF89A94;

    struct SafeCall {
        address target;
        bytes data;
    }

    function _checkCurrentDeployment() internal view {
        require(block.chainid == ETH_MAINNET, "Expected Ethereum mainnet");
        require(getProxyAdmin(ROUTER) == ADMIN, "Router admin changed");
        require(
            getProxyImplementation(ROUTER) == OLD_IMPL,
            "Router implementation changed"
        );
        require(
            keccak256(bytes(ProxyAdmin(ADMIN).UPGRADE_INTERFACE_VERSION()))
                == keccak256("5.0.0"),
            "Unexpected ProxyAdmin interface"
        );
        require(
            ProxyAdmin(ADMIN).owner() == ENG_SAFE, "ProxyAdmin owner changed"
        );
        LagrangeQueryRouter router = LagrangeQueryRouter(ROUTER);
        require(router.owner() == ENG_SAFE, "Router owner changed");
        require(
            address(router.getDefaultQueryExecutor()) == OLD_EXECUTOR,
            "Default executor changed"
        );
        address[] memory enabled = router.getEnabledExecutors();
        require(
            enabled.length == 1 && enabled[0] == OLD_EXECUTOR,
            "Enabled executors changed"
        );

        QueryExecutor old = QueryExecutor(OLD_EXECUTOR);
        require(
            old.owner() == ENG_SAFE && old.getRouter() == ROUTER,
            "Executor changed"
        );
        require(old.getDBManager() == DB_MANAGER, "Database manager changed");
        require(old.getFeeCollector() == COLLECTOR, "Collector changed");
        require(
            FeeCollector(payable(COLLECTOR)).owner() == ENG_SAFE,
            "Collector owner changed"
        );
    }

    function _newContracts(QueryExecutor.Config memory config)
        internal
        returns (LagrangeQueryRouter implementation, QueryExecutor executor)
    {
        implementation = new LagrangeQueryRouter(IERC20(MAINNET_LA));
        executor = new QueryExecutor(
            ENG_SAFE, ROUTER, DB_MANAGER, payable(COLLECTOR), config
        );
    }

    function _safeCalls(
        LagrangeQueryRouter implementation,
        QueryExecutor executor
    ) internal pure returns (SafeCall[3] memory calls) {
        calls[0] = SafeCall(
            ADMIN,
            abi.encodeCall(
                ProxyAdmin.upgradeAndCall,
                (
                    ITransparentUpgradeableProxy(ROUTER),
                    address(implementation),
                    ""
                )
            )
        );
        calls[1] = SafeCall(
            ROUTER,
            abi.encodeCall(
                LagrangeQueryRouter.setDefaultQueryExecutor, (executor)
            )
        );
        calls[2] = SafeCall(
            ROUTER,
            abi.encodeCall(
                LagrangeQueryRouter.setExecutorEnabled,
                (QueryExecutor(OLD_EXECUTOR), false)
            )
        );
    }

    function _safeBatch(SafeCall[3] memory calls)
        internal
        pure
        returns (string memory)
    {
        string memory batch = string.concat(
            '{"version":"1.0","chainId":"1","createdAt":0,"meta":{"name":"LPN V2 LA fees","createdFromSafeAddress":"',
            cheats.toString(ENG_SAFE),
            '"},"transactions":['
        );
        for (uint256 i; i < calls.length; ++i) {
            batch = string.concat(
                batch,
                i == 0 ? "" : ",",
                '{"to":"',
                cheats.toString(calls[i].target),
                '","value":"0","data":"',
                cheats.toString(calls[i].data),
                '","contractMethod":null,"contractInputsValues":null}'
            );
        }
        return string.concat(batch, "]}");
    }
}

/// @notice Prepare the two new contracts. Only the Eng Safe can execute the three calls.
contract UpgradeLPNV2Fees is Script, MainnetFeeUpgrade {
    function run() external {
        _checkCurrentDeployment();
        QueryExecutor.Config memory config = readExecutorConfig();
        require(
            config.provingPricePerBlock == 0,
            "Initial proving price must be zero"
        );

        vm.startBroadcast();
        (LagrangeQueryRouter implementation, QueryExecutor executor) =
            _newContracts(config);
        vm.stopBroadcast();

        console.log("Router implementation", address(implementation));
        console.log("New executor", address(executor));
        console.log("LA wei per block", config.provingPricePerBlock);
        console.log("Eng Safe, one atomic batch, zero ETH per call", ENG_SAFE);
        console.log(_safeBatch(_safeCalls(implementation, executor)));
    }
}
