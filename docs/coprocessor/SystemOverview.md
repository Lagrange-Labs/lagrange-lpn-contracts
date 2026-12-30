# Lagrange ZK Coprocessor On-Chain System Overview

_The Lagrange ZK Prover Network_ (LPN) is a decentralized network for proof generation. Built on top of the LPN is the _Lagrange ZK Coprocessor_, a system that enables smart contracts to query historical blockchain data with zero-knowledge proofs for verification of data integrity.

## Features & Use Cases

The LPN ZK-Coprocessor enables several distinct features:

1. **Historical Data Analysis**: Query and analyze historical blockchain data directly from a smart contract
2. **Data Verification**: Verify query results cryptographically using zero-knowledge proofs
3. **Cross-Chain Data Access**: Access, query, and aggregate data across multiple blockchains
4. **Efficient Indexing**: Get indexed data without building and maintaining custom indexers
5. **Trustlessness**: The verifiability of query data means the system is as trustless as the blockchain itself

Some common ideas include:

- A DeFi protocol that wants to reward users based on historical engagement
- A DeFi protocol that wants to calculate a TWAP (Time-Weighted Average Price) for a token
- A governance protocol that wants to assess historical participation of a user
- An NFT project that wants to analyze historical ownership of a particular token

## Fees

A V2 query has two fees, both collected when the client submits the request.

* **ETH** covers proof verification, the client callback and any fixed or proportional protocol fees. `getFee(queryHash, callbackGasLimit, blockRange)` returns the required amount in wei. The quote can change with the block's base fee.
* **LA** pays for proof generation. `getProvingFee(queryHash, blockRange)` returns `provingPricePerBlock * blockRange` in LA wei. The range includes both endpoints, so `blockRange = endBlock - startBlock + 1`. A query from block 100 through block 109 costs ten times the price per block.

The router quotes its default executor. For `requestTo`, obtain both quotes directly from the selected executor. Each executor has its own fee configuration.

The executor's `FeeCollector` receives both payments. Only its owner can withdraw funds. Prover payouts are handled separately from query fee collection.

## Modularity & Upgradability

The `LagrangeQueryRouter` and `DatabaseManager` use transparent proxies. The router proxy provides a stable address for requests and LA approvals when the executor changes. The database manager proxy preserves registered tables and queries across implementation upgrades.

Changing the default `QueryExecutor` leaves the previous executor enabled. It can still accept requests through `requestTo` at its configured price. Pending responses also require the original executor, so complete them before disabling it.

## Architecture

The core system consists of eight contracts.

1. `RouterProxy` - The entrypoint for client requests and callbacks, and the spender approved to collect LA.
1. `Router` - The implementation contract for the `RouterProxy`.
1. `RouterProxyAdmin` - The admin contract for the `RouterProxy`.
1. `DatabaseManager` - The contract that reflects the state of the database that the LPN is indexing offchain. This is where new queries are registered.
1. `DatabaseManagerProxy` - The proxy contract for the `DatabaseManager`.
1. `DatabaseManagerProxyAdmin` - The admin contract for the `DatabaseManagerProxy`.
1. `QueryExecutor` - Validates requests and Groth16 proofs, calculates both fees and forwards ETH.
1. `FeeCollector` - Receives ETH and LA for the executor.

```mermaid
---
title: Architecture
---
graph TD
    %% Router Components
    RPA[Router Proxy Admin] <--> RP[Router Proxy] --> RI[Router Impl]

    %% Database Components
    DBPA[DB Proxy Admin] <--> DMP[Database Manager Proxy] --> DRI[Database Manager Impl]

    %% Query Execution Components
    QE[Query Executor]

    %% Fee Collection
    FC[Fee Collector]

    %% Connections
    RP <--> QE
    QE -->|ETH| FC
    RP -->|transferFrom| LA[LA Token]
    LA -->|LA from client| FC
    QE --> DMP
```

## Request Flow

1. The client obtains both quotes and approves the **router proxy** to spend the quoted LA amount on the token returned by `getLAToken()`. A zero proving fee requires no approval or token transfer.
2. The client calls `request` with ETH. The router forwards the request and ETH to the default executor. `requestTo` selects a specific enabled executor instead.
3. The executor validates the block range and confirms with the `DatabaseManager` that the query is active. It rejects insufficient ETH. Otherwise, it records the request and forwards all supplied ETH to its `FeeCollector`, including any excess.
4. The executor emits `NewRequest` with the ETH amount in `fee` and the LA amount in the final field, `provingFee`. It returns `(requestId, provingFee)` to the router.
5. The router transfers the proving fee directly from its caller to the same collector, emits `NewRequest(requestId, queryExecutor, client)` and returns `requestId`. If the LA transfer fails, the entire transaction reverts, including the request record, ETH transfer and events.

When using [LPNClientV2Example](../../src/v2/client/LPNClientV2Example.sol), the user approves the example client. The client checks that the ETH payment exactly matches the current quote, pulls LA from the user and approves the router for that request's proving fee.

```mermaid
---
title: Request Flow
---
sequenceDiagram
    participant C as Client Contract
    participant R as Router Proxy
    participant QE as Query Executor
    participant DBM as Database Manager
    participant LA as LA Token
    participant FC as Fee Collector

    C->>R: Get ETH and LA quotes
    R->>QE: Get fees
    QE-->>R: ETH and LA amounts
    R-->>C: ETH and LA amounts
    opt Nonzero proving fee
        C->>LA: approve(routerProxy, provingFee)
    end
    C->>R: request with ETH
    R->>QE: Forward request and ETH
    QE->>DBM: isQueryActive(queryHash)
    DBM-->>QE: Active
    QE->>FC: Transfer all supplied ETH
    QE-->>R: requestId, provingFee
    opt Nonzero proving fee
        R->>LA: transferFrom(client, feeCollector, provingFee)
        Note over LA,FC: LA moves from the client to the collector
    end
    R-->>C: requestId
```

## Response Flow

1. The Lagrange relayer sends the response to the router with the request ID and original executor address.
2. The router checks that the executor is enabled and forwards the response to it.
3. The executor verifies the Groth16 proof against the stored request and returns the result to the router.
4. The router calls the client's `lpnCallback` and records whether it succeeded in `NewResponse`. A failed callback does not reverse the verified response or the fees collected at request time.

```mermaid
---
title: Response Flow
---
graph TD
    %% Components
    R[Router]
    CL[Client Contract]
    QE[Query Executor]

    %% Response Flow
    RL[Relayer] -- respond() --> R
    R --> QE
    QE --> R
    R -- lpnCallback() --> CL
```
