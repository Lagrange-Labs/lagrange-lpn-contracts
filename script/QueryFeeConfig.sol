// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {vm} from "./utils/Proxy.sol";
import {QueryExecutor} from "../src/v2/QueryExecutor.sol";

address constant MAINNET_LA = 0x0fc2a55d5BD13033f1ee0cdd11f60F7eFe66f467;

function readProvingPrice() view returns (uint96) {
    // Explicit zero disables LA proving fees. Missing or oversized values fail.
    return SafeCast.toUint96(vm.envUint("PROVING_PRICE_PER_BLOCK"));
}

// The legacy getConfig() tuple uses different field positions and units.
function readExecutorConfig() view returns (QueryExecutor.Config memory) {
    uint24 maxQueryRange = SafeCast.toUint24(vm.envUint("MAX_QUERY_RANGE"));
    require(maxQueryRange != 0, "Invalid max query range");

    return QueryExecutor.Config({
        protocolFeePPT: SafeCast.toUint8(vm.envUint("PROTOCOL_FEE_PPT")),
        baseFeePercentage: SafeCast.toUint16(vm.envUint("BASE_FEE_PERCENTAGE")),
        verificationGas: SafeCast.toUint24(vm.envUint("VERIFICATION_GAS")),
        protocolFeeFixed: SafeCast.toUint24(vm.envUint("PROTOCOL_FEE_FIXED")),
        maxQueryRange: maxQueryRange,
        provingPricePerBlock: readProvingPrice()
    });
}
