# Enter L2 Smart Contracts

This repository contains the smart contracts for Enter L2, a ZK Rollup-based stablecoin payment network focused on everyday transactions using USDC/USDT.

## Overview

Enter L2 provides:
- **Role-Based Wallets**: Consumer wallets (receive-only) and merchant wallets (full functionality)
- **Zero-Fee Consumer Payments**: Merchants absorb transaction fees
- **Rapid Settlement**: 5-second transaction confirmations
- **Naming System**: ENS-like usernames and phone number resolution
- **Merchant Fund Control**: Withdrawal whitelists and daily limits
- **Staking & Profit-Sharing**: Token staking for transaction fee revenue sharing

## Architecture

### Core Contracts

- **StateManager**: Manages L2 state root and batch submissions with ZK proof verification
- **Bridge**: Handles USDC/USDT deposits and withdrawals between L1 and L2
- **IVerifier**: Interface for ZK proof verification (implementation in private circuits repo)

### Wallet System

- **ConsumerWallet**: Receive-only wallets for consumers with merchant authorization
- **MerchantWallet**: Full-featured wallets with whitelist controls and daily limits
- **WalletFactory**: Factory for creating consumer and merchant wallets

### Naming System

- **NameRegistry**: ENS-like naming system for human-readable wallet addresses
- **PhoneResolver**: Links phone numbers to wallet addresses with verification

### Staking

- **StakingPool**: Token staking with lock periods and profit-sharing from transaction fees

## Installation

```bash
npm install
```

## Configuration

Copy `.env.example` to `.env` and configure:

```bash
cp .env.example .env
```

Required environment variables:
- `PRIVATE_KEY`: Deployer private key
- `SEPOLIA_RPC_URL`: Sepolia testnet RPC URL
- `MAINNET_RPC_URL`: Ethereum mainnet RPC URL
- `ETHERSCAN_API_KEY`: Etherscan API key for verification

## Compilation

```bash
npm run build
```

## Testing

```bash
npm test
```

Run with coverage:
```bash
npm run coverage
```

## Deployment

### Local Development
```bash
npx hardhat node
npm run deploy:localhost
```

### Testnet
```bash
npm run deploy:sepolia
```

### Mainnet
```bash
npm run deploy:mainnet
```

## Contract Addresses

After deployment, contract addresses will be saved to `deployments/` directory.

## Security Features

### Consumer Wallets
- Can only receive payments from authorized merchants
- Cannot initiate transfers (except to naming/staking contracts)
- Owner-controlled merchant authorization

### Merchant Wallets
- Withdrawal whitelist controls
- Daily withdrawal limits per address
- Multi-operator support
- Lock period enforcement

### Bridge Security
- ZK proof verification for withdrawals
- 24-hour withdrawal delay
- Supported token whitelist
- Replay protection with nonces

### Staking Security
- Lock periods with multipliers (up to 3x for 1-year lock)
- Automatic reward distribution
- Emergency withdrawal after lock expiry

## Gas Optimization

- Minimal proxy pattern for wallet deployment
- Batch operations where possible
- Efficient storage layouts
- Event-based indexing

## Upgradeability

Core contracts use OpenZeppelin's upgradeable proxy pattern:
- StateManager: Upgradeable
- Bridge: Upgradeable  
- WalletFactory: Upgradeable
- NameRegistry: Upgradeable
- PhoneResolver: Upgradeable
- StakingPool: Upgradeable

Wallet implementations are immutable but can be updated via factory.

## Integration

### Creating Wallets

```solidity
// Create consumer wallet
address consumerWallet = walletFactory.createConsumerWallet(userAddress);

// Create merchant wallet
address merchantWallet = walletFactory.createMerchantWallet(
    userAddress,
    true,  // whitelist enabled
    1000e6 // 1000 USDC daily limit
);
```

### Bridge Operations

```solidity
// Deposit USDC to L2
usdc.approve(bridge, amount);
bridge.deposit(usdc, amount, l2Recipient);

// Request withdrawal (requires ZK proof)
bridge.requestWithdrawal(usdc, amount, nonce, proof);

// Process withdrawal after delay
bridge.processWithdrawal(withdrawalId);
```

### Name Registration

```solidity
// Register name
nameRegistry.register{value: fee}("alice", userAddress, resolver);

// Resolve name to address
(address wallet, bool verified) = phoneResolver.resolvePhone(phoneHash);
```

## License

MIT License - see LICENSE file for details.

## Contributing

1. Fork the repository
2. Create a feature branch
3. Add tests for new functionality
4. Ensure all tests pass
5. Submit a pull request

## Audit Status

⚠️ **These contracts have not been audited yet. Do not use in production.**

Planned audits:
- [ ] Trail of Bits
- [ ] Consensys Diligence
- [ ] OpenZeppelin

## Support

For questions and support:
- GitHub Issues: [Create an issue](https://github.com/enter-l2/contracts/issues)
- Documentation: [docs.enterl2.com](https://docs.enterl2.com)
- Discord: [Join our community](https://discord.gg/enterl2)
