# Lagrange ZK Prover Network Contracts

This repository contains smart contracts for the Lagrange ZK Prover Network. These contracts are designed to manage queries, responses, and client interactions within the LPN ecosystem.

You can find the [user documentation here](https://docs.lagrange.dev/zk-coprocessor/overview)

# Guide for Maintainers

## Environment Setup

## Pre-requisites

* [Foundry](https://book.getfoundry.sh)
* [Just](https://github.com/casey/just)

## Optional

* [Bun](https://bun.com/)
* [Docker](https://www.docker.com/)
* [Aderyn](https://github.com/Cyfrin/aderyn)
* [Glow](https://github.com/charmbracelet/glow)
* [Lintspec](https://github.com/beeb/lintspec)
* [Vertigo-rs](https://github.com/RareSkills/vertigo-rs)
* [Graphviz](https://graphviz.org/)

## List Commands
```bash
just --list
```

## Install Dependencies

```bash
just install
```

## Build & Test

```bash
just build
just test
```

## Static Analysis

This requires docker, aderyn, glow

```bash
just slither
just aderyn
```

## Lint

This requires bun & lintspec

```bash
just lint
just lintspec
```

## Deploy

The deploy and update commands broadcast transactions.

* Private key and Etherscan API key *must* be supplied as environment variables.
* Set the appropriate `ENV` var: prod, test, or dev-X
* Set `PP_VERSION` and `GROTH16_CURVE` (default `bn254`) to match the worker release.
* Set `PROVING_PRICE_PER_BLOCK` in LA wei per block. Use `0` explicitly for free proving.
* Set `LA_TOKEN_ADDRESS` for fresh deployments outside Ethereum mainnet and Anvil.
  Mainnet uses the existing LA token and Anvil creates a `TestERC20`.
* Ensure the RPC is configured for the chain you want to deploy to in foundry.toml
* Note that md5 is a required system dependency, make sure you have it installed

```bash
export PRIVATE_KEY=<...>
export ETHERSCAN_API_KEY=<...>
export ENV=<dev-x/test/prod>
just deploy-v2 [chain]
```

## Update

To replace the executor on a router that already supports LA fees, set the
deployment variables above except `LA_TOKEN_ADDRESS`. The [executor configuration](script/QueryFeeConfig.sol)
also requires `BASE_FEE_PERCENTAGE`, `VERIFICATION_GAS`, `PROTOCOL_FEE_PPT`,
`PROTOCOL_FEE_FIXED` and `MAX_QUERY_RANGE`.

The recipe requires a chain argument but broadcasts to **all chains selected by `ENV`**.
Only `dev-0`, `dev-1` and `dev-3` switch the default executor automatically.
On other networks, the router owner must call `setDefaultQueryExecutor`.

```bash
just update-v2-executors [chain]
```

## Design

See the following design docs:
* [ZK-Coprocessor System Overview](docs/coprocessor/SystemOverview.md)

## Credit - [Gnark](https://github.com/Consensys/gnark)
We would like to thank and recognize Consensys and the gnark team for their work, which we use to generate a Solidity verifier for onchain verification of our proofs.
