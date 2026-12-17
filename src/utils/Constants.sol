// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

uint256 constant CANARY =
    0xDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEF;

uint256 constant LOCAL = 1337;
uint256 constant ANVIL = 31337;

uint256 constant ETH_MAINNET = 1;
uint256 constant ETH_SEPOLIA = 11155111;
uint256 constant ETH_HOLESKY = 17000;
uint256 constant ETH_HOODI = 560048;

// OP Stack Chains

uint256 constant BASE_MAINNET = 8453;
uint256 constant BASE_SEPOLIA = 84532;

uint256 constant FRAXTAL_MAINNET = 252;
uint256 constant FRAXTAL_HOLESKY = 2522;

uint256 constant MANTLE_MAINNET = 5000;
uint256 constant MANTLE_SEPOLIA = 5003;

// Other Chains

uint256 constant POLYGON_ZKEVM_MAINNET = 1101;

uint256 constant SCROLL_MAINNET = 534352;
uint256 constant SCROLL_SEPOLIA = 534351;

// Addresses & constants

address constant OP_STACK_L1_BLOCK_PREDEPLOY_ADDR =
    0x4200000000000000000000000000000000000015;

address constant L1_BASE_BRIDGE = 0x3154Cf16ccdb4C6d922629664174b904d80F2C35;

address constant L1_FRAXTAL_BRIDGE = 0x34C0bD5877A5Ee7099D0f5688D65F4bB9158BDE2;
address constant L1_FRAXTAL_HOLESKY_BRIDGE =
    0x0BaafC217162f64930909aD9f2B27125121d6332;

address constant L1_MANTLE_BRIDGE = 0xb4133552BA49dFb60DA6eb5cA0102d0f94ce071f;
address constant L1_MANTLE_SEPOLIA_BRIDGE =
    0xf26e9932106E6477a4Ae15dA0eDDCdB985065a1a;

address constant PUDGEY_PENGUINS = 0xBd3531dA5CF5857e7CfAA92426877b022e612cf8;

uint256 constant PUDGEY_PENGUINS_MAPPING_SLOT = 2;
uint256 constant PUDGEY_PENGUINS_LENGTH_SLOT = 8;

uint256 constant LAGRANGE_LOONS_MAPPING_SLOT = 2;
uint256 constant LAGRANGE_LOONS_LENGTH_SLOT = 8;

uint256 constant TEST_ERC20_MAPPING_SLOT = 4;

/// @notice Returns true if the current chain is an Ethereum L1 network (mainnet, Sepolia, Holesky, or Hoodi).
/// @return isEthereumChain True if `block.chainid` matches one of the supported Ethereum L1 chain IDs.
function isEthereum() view returns (bool) {
    return block.chainid == ETH_MAINNET || block.chainid == ETH_SEPOLIA
        || block.chainid == ETH_HOLESKY || block.chainid == ETH_HOODI;
}

/// @notice Returns true if the current chain is an OP Stack chain.
/// @return isOPStackChain True if the OP Stack L1 block predeploy contract exists.
function isOPStack() view returns (bool) {
    uint32 size;
    assembly {
        size := extcodesize(OP_STACK_L1_BLOCK_PREDEPLOY_ADDR)
    }
    return (size > 0);
}

/// @notice Returns true if the current chain is Polygon zkEVM (CDK) mainnet.
/// @return isCDKChain True if `block.chainid` equals Polygon zkEVM mainnet.
function isCDK() view returns (bool) {
    return block.chainid == POLYGON_ZKEVM_MAINNET;
}

/// @notice Returns true if the current chain is Mantle (mainnet or Sepolia testnet).
/// @return isMantleChain True if `block.chainid` matches a Mantle chain ID.
function isMantle() view returns (bool) {
    return block.chainid == MANTLE_MAINNET || block.chainid == MANTLE_SEPOLIA;
}

/// @notice Returns true if the current chain is Scroll (mainnet or Sepolia testnet).
/// @return isScrollChain True if `block.chainid` matches a Scroll chain ID.
function isScroll() view returns (bool) {
    return block.chainid == SCROLL_MAINNET || block.chainid == SCROLL_SEPOLIA;
}

/// @notice Returns true if the current chain is a local development chain.
/// @return isLocalChain True if `block.chainid` equals LOCAL or ANVIL.
function isLocal() view returns (bool) {
    return block.chainid == LOCAL || block.chainid == ANVIL;
}

/// @notice Returns true if the current chain is an L1 whose own blocks are the L1 blocks:
/// Ethereum networks and local development chains.
/// @return isL1Chain True if the chain is Ethereum or a local development chain.
function isL1() view returns (bool) {
    return isEthereum() || isLocal();
}

/// @notice Returns true if the current chain is a supported testnet.
/// @return isTestnetChain True if `block.chainid` matches one of the known testnet chain IDs.
function isTestnet() view returns (bool) {
    uint256[6] memory testnets = [
        ETH_SEPOLIA,
        ETH_HOLESKY,
        BASE_SEPOLIA,
        FRAXTAL_HOLESKY,
        MANTLE_SEPOLIA,
        SCROLL_SEPOLIA
    ];
    return chainMatches(testnets);
}

/// @notice Returns true if the current chain is a supported mainnet.
/// @return isMainnetChain True if `block.chainid` matches one of the known mainnet chain IDs.
function isMainnet() view returns (bool) {
    uint256[6] memory mainnets = [
        ETH_MAINNET,
        BASE_MAINNET,
        FRAXTAL_MAINNET,
        MANTLE_MAINNET,
        POLYGON_ZKEVM_MAINNET,
        SCROLL_MAINNET
    ];
    return chainMatches(mainnets);
}

/// @dev NOTE that Scroll plans to add blockhash/block number support in a future hardfork
/// https://github.com/scroll-tech/scroll-contracts/issues/66
/// @notice Returns true if the current chain supports L1 block data access.
/// @return supports True if the chain is an L1 (see isL1) or OP Stack.
function supportsL1BlockData() view returns (bool) {
    return isL1() || isOPStack();
}

/// @notice Returns true if the provided list contains the current `block.chainid`.
/// @param chains Fixed-size list of chain IDs to compare against.
/// @return matches True if any entry equals `block.chainid`.
function chainMatches(uint256[6] memory chains) view returns (bool) {
    for (uint256 i = 0; i < chains.length; ++i) {
        if (chains[i] == block.chainid) return true;
    }
    return false;
}
