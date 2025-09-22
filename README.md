# LiquidBitcoin

LiquidBitcoin is a cross-chain AMM liquidity pool for Liquid Network Bitcoin and Stacks tokens, enabling seamless decentralized trading and liquidity provision between Bitcoin on Liquid Network and tokens on the Stacks blockchain.

## Overview

LiquidBitcoin provides a decentralized automated market maker (AMM) that facilitates cross-chain liquidity between Bitcoin on the Liquid Network and STX tokens on the Stacks blockchain. The protocol uses a constant product formula (x * y = k) for price discovery and implements a bridging mechanism to enable Bitcoin transfers between networks.

## Features

- **Cross-Chain AMM**: Automated market maker enabling swaps between Liquid Bitcoin and STX tokens
- **Liquidity Provision**: Users can provide liquidity and earn fees from trading activity
- **Bridge Integration**: Seamless Bitcoin transfers between Liquid Network and Stacks blockchain
- **Slippage Protection**: Built-in slippage protection for all trading operations
- **Fee Structure**: 0.3% trading fee with configurable protocol fees
- **Security Features**: Authorization-based bridge operations and comprehensive error handling
- **LP Token System**: Fungible LP tokens representing proportional pool ownership

## Technical Specifications

- **Blockchain**: Stacks
- **Language**: Clarity
- **Version**: 1.0.0
- **Clarity Version**: 2
- **Epoch**: 2.5
- **Precision**: 6 decimals (1,000,000)
- **Trading Fee**: 0.3% (3000/1000000)
- **Protocol Fee**: Configurable (default 0.03%)
- **Minimum Liquidity**: 1,000 units (anti-manipulation protection)

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js 18+ and npm
- Stacks wallet for testnet/mainnet deployment

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd LiquidBitcoin
```

2. Navigate to the contract directory:
```bash
cd LiquidBitcoin_contract
```

3. Install dependencies:
```bash
npm install
```

4. Run tests:
```bash
npm test
```

5. Run tests with coverage:
```bash
npm run test:report
```

## Contract Functions

### Pool Management

#### `initialize-pool`
```clarity
(initialize-pool (initial-bitcoin uint) (initial-stx uint))
```
Initializes the liquidity pool with initial reserves. Only callable by contract owner.

#### `add-liquidity`
```clarity
(add-liquidity (bitcoin-amount uint) (stx-amount uint) (min-lp-tokens uint))
```
Adds liquidity to the pool and mints LP tokens proportionally.

#### `remove-liquidity`
```clarity
(remove-liquidity (lp-amount uint) (min-bitcoin uint) (min-stx uint))
```
Removes liquidity from the pool and burns LP tokens.

### Trading Functions

#### `swap-stx-for-bitcoin`
```clarity
(swap-stx-for-bitcoin (stx-in uint) (min-bitcoin-out uint))
```
Swaps STX tokens for Bitcoin with slippage protection.

#### `swap-bitcoin-for-stx`
```clarity
(swap-bitcoin-for-stx (bitcoin-in uint) (min-stx-out uint))
```
Swaps Bitcoin for STX tokens with slippage protection.

### Bridge Functions

#### `bridge-bitcoin-in`
```clarity
(bridge-bitcoin-in (amount uint) (user principal) (liquid-tx-id (string-ascii 64)))
```
Credits Bitcoin from Liquid Network to user's balance. Only callable by authorized bridges.

#### `bridge-bitcoin-out`
```clarity
(bridge-bitcoin-out (amount uint) (destination-address (string-ascii 64)))
```
Creates a bridge request to withdraw Bitcoin to Liquid Network.

#### `complete-bridge-request`
```clarity
(complete-bridge-request (request-id uint) (success bool))
```
Completes or fails a bridge request. Only callable by authorized bridges.

### Administrative Functions

#### `authorize-bridge`
```clarity
(authorize-bridge (bridge principal))
```
Authorizes a bridge operator. Only callable by contract owner.

#### `revoke-bridge-authorization`
```clarity
(revoke-bridge-authorization (bridge principal))
```
Revokes bridge authorization. Only callable by contract owner.

#### `set-protocol-fee-rate`
```clarity
(set-protocol-fee-rate (new-rate uint))
```
Updates the protocol fee rate (max 5%). Only callable by contract owner.

### Read-Only Functions

#### `get-reserves`
Returns current pool reserves for both assets.

#### `get-user-liquidity`
Returns user's LP token balance.

#### `get-user-balance`
Returns user's Bitcoin and STX balances.

#### `get-stx-to-bitcoin-price`
Calculates expected Bitcoin output for STX input.

#### `get-bitcoin-to-stx-price`
Calculates expected STX output for Bitcoin input.

#### `get-bridge-request`
Returns bridge request details by ID.

#### `is-bridge-authorized`
Checks if a principal is an authorized bridge.

#### `get-pool-stats`
Returns comprehensive pool statistics.

## Usage Examples

### Adding Liquidity

```clarity
;; Add 1000 STX and proportional Bitcoin amount
(contract-call? .LiquidBitcoin add-liquidity u1000000 u1000000 u950000)
```

### Swapping Tokens

```clarity
;; Swap 100 STX for Bitcoin with 1% slippage tolerance
(contract-call? .LiquidBitcoin swap-stx-for-bitcoin u100000000 u99000)

;; Swap 0.01 Bitcoin for STX with 1% slippage tolerance
(contract-call? .LiquidBitcoin swap-bitcoin-for-stx u1000000 u99000000)
```

### Bridge Operations

```clarity
;; Request bridge out to Liquid Network
(contract-call? .LiquidBitcoin bridge-bitcoin-out u1000000 "lq1abc...xyz")

;; Check bridge request status
(contract-call? .LiquidBitcoin get-bridge-request u1)
```

## Deployment Guide

### Testnet Deployment

1. Configure testnet settings in `settings/Testnet.toml`
2. Deploy using Clarinet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply -p testnet
```

### Mainnet Deployment

1. Configure mainnet settings in `settings/Mainnet.toml`
2. Deploy using Clarinet:
```bash
clarinet deployments generate --mainnet
clarinet deployments apply -p mainnet
```

### Post-Deployment Setup

1. Initialize the pool with initial liquidity
2. Authorize bridge operators
3. Configure protocol fee rates if needed

## Security Considerations

### Access Controls
- Contract owner has exclusive rights to pool initialization and administrative functions
- Bridge operations require explicit authorization
- Bridge authorization can be revoked by contract owner

### Economic Security
- Minimum liquidity requirement prevents manipulation attacks
- Slippage protection on all trading operations
- Fee mechanisms provide sustainable incentives

### Bridge Security
- Bridge requests require explicit completion by authorized operators
- Failed bridge requests automatically refund users
- Transaction ID tracking for Liquid Network integration

### Error Handling
- Comprehensive error codes for all failure scenarios
- Input validation on all public functions
- Balance and authorization checks before state changes

## Error Codes

- `u100`: ERR-OWNER-ONLY - Function restricted to contract owner
- `u101`: ERR-NOT-TOKEN-OWNER - Insufficient token ownership
- `u102`: ERR-INSUFFICIENT-BALANCE - Insufficient balance for operation
- `u103`: ERR-INSUFFICIENT-LIQUIDITY - Pool lacks sufficient liquidity
- `u104`: ERR-INVALID-AMOUNT - Invalid amount provided
- `u105`: ERR-SLIPPAGE-TOO-HIGH - Slippage exceeds tolerance
- `u106`: ERR-POOL-NOT-INITIALIZED - Pool not yet initialized
- `u107`: ERR-POOL-ALREADY-INITIALIZED - Pool already initialized
- `u108`: ERR-INVALID-TOKEN - Invalid token specified
- `u109`: ERR-BRIDGE-NOT-AUTHORIZED - Bridge not authorized
- `u110`: ERR-INVALID-BRIDGE-REQUEST - Invalid bridge request

## Testing

Run the test suite:

```bash
npm test
```

Run tests with coverage and cost analysis:

```bash
npm run test:report
```

Watch mode for development:

```bash
npm run test:watch
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests for new functionality
5. Ensure all tests pass
6. Submit a pull request

## License

This project is licensed under the ISC License.

## Audit Status

This smart contract has not been audited. Use at your own risk in production environments.

## Support

For support and questions, please open an issue in the repository.