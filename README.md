# On-Chain Management System for Employee Stock Options and Vesting Schedules

A blockchain-based platform built on the Stacks blockchain that enables companies to issue, manage, and automate employee stock option (ESO) programs with transparent, immutable vesting schedules. This system leverages Bitcoin's security through Stacks' Proof of Transfer (PoX) consensus mechanism to provide a trustworthy, decentralized alternative to traditional equity management systems.

## Key Features

- **Automated Vesting Schedules**: Smart contracts automatically calculate and enforce vesting based on time or milestones
- **Option Grant Management**: Create and manage employee stock option grants with customizable terms
- **Real-Time Vesting Tracking**: Employees can view their current vesting progress and upcoming milestones
- **Automated Option Exercise**: Streamlined process for employees to exercise vested options
- **Compliance Reporting**: Generate SEC-compliant reports and audit trails
- **Cap Table Management**: Real-time cap table with dilution tracking
- **Employee Portal**: User-friendly dashboard for equity visibility and management
- **Admin Dashboard**: Comprehensive tools for program administration and monitoring
- **Bitcoin Settlement**: Optional direct Bitcoin settlement for option exercises
- **Immutable Audit Trail**: Complete transaction history recorded on-chain

## Technology Stack

- **Blockchain**: Stacks (Bitcoin L2)
- **Smart Contracts**: Clarity (Stacks native language)
- **Consensus**: Proof of Transfer (PoX)
- **Settlement Layer**: Bitcoin
- **Testing Framework**: Vitest with Clarinet SDK
- **Development Environment**: Clarinet
- **Runtime**: Node.js 18+
- **Package Manager**: npm

## Prerequisites

Before setting up the project, ensure you have the following installed:

- **Node.js**: Version 18.0.0 or higher
- **npm**: Version 9.0.0 or higher
- **Clarinet**: Latest version (install via `npm install -g @hirosystems/clarinet`)
- **Git**: For version control
- **Docker**: Required for running local devnet (optional but recommended)
- **Stacks Wallet**: For testnet/mainnet interactions (Xverse or Hiro Wallet)

### Verify Installation

```bash
node --version
npm --version
clarinet --version
```

## Installation & Setup

### 1. Clone the Repository

```bash
git clone https://github.com/your-org/On-Chain-Management-of-Employee-Stock-Option-and-Vesting-Schedules.git
cd On-Chain-Management-of-Employee-Stock-Option-and-Vesting-Schedules
```

### 2. Install Dependencies

```bash
npm install
```

This installs:
- `@hirosystems/clarinet-sdk`: Clarinet SDK for testing
- `@stacks/transactions`: Stacks transaction library
- `vitest`: Testing framework
- `vitest-environment-clarinet`: Clarinet test environment

### 3. Configure Environment Variables

Create a `.env` file in the project root:

```bash
# Network Configuration
STACKS_NETWORK=devnet  # Options: devnet, testnet, mainnet
STACKS_API_URL=http://localhost:3999

# Deployer Account (for testnet/mainnet)
DEPLOYER_MNEMONIC="your-mnemonic-phrase-here"

# Contract Configuration
PROGRAM_ADMIN=ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM
INITIAL_SUPPLY=1000000

# Optional: Bitcoin Settlement
BITCOIN_NETWORK=testnet
```

### 4. Set Up Local Development Environment

#### Option A: Using Clarinet Devnet (Recommended)

```bash
# Start the local devnet
clarinet integrate

# In another terminal, run tests
npm run test
```

#### Option B: Using Stacks Testnet

Update `settings/Testnet.toml`:

```toml
[network]
name = "testnet"
stacks_node_rpc_address = "https://api.testnet.hiro.so"
deployment_fee_rate = 10

[accounts.deployer]
mnemonic = "your-testnet-mnemonic-here"
```

### 5. Deploy Smart Contracts to Testnet

```bash
# Deploy to testnet
clarinet deployments apply --network testnet

# Verify deployment
clarinet deployments list --network testnet
```

## Project Structure

```
.
├── README.md                          # This file
├── PRD-ESO-Vesting-System.md         # Product Requirements Document
├── Clarinet.toml                      # Clarinet project configuration
├── package.json                       # Node.js dependencies
├── tsconfig.json                      # TypeScript configuration
├── vitest.config.js                   # Vitest configuration
│
├── contracts/                         # Clarity smart contracts
│   ├── eso-program.clar              # Main ESO program contract
│   ├── grant.clar                    # Grant management contract
│   ├── vesting-schedule.clar         # Vesting calculation contract
│   ├── exercise.clar                 # Option exercise contract
│   ├── token.clar                    # SIP-010 token contract
│   └── traits/                       # Contract traits/interfaces
│
├── tests/                             # Test files
│   ├── eso-program.test.ts           # ESO program tests
│   ├── grant.test.ts                 # Grant management tests
│   ├── vesting-schedule.test.ts      # Vesting calculation tests
│   ├── exercise.test.ts              # Exercise functionality tests
│   └── integration.test.ts           # Integration tests
│
└── settings/                          # Network configurations
    ├── Devnet.toml                   # Local development network
    ├── Testnet.toml                  # Stacks testnet configuration
    └── Mainnet.toml                  # Stacks mainnet configuration
```

## Usage

### Create an ESO Program

```clarity
;; In your Clarity contract
(contract-call? .eso-program create-program
  {
    name: "2024 Stock Option Plan",
    total-shares: u1000000,
    exercise-price: u100,
    admin: tx-sender
  }
)
```

### Issue Grants to Employees

```clarity
(contract-call? .grant create-grant
  {
    program-id: u1,
    employee: 'ST1EMPLOYEE1234567890ABCDEF1234567890ABCDEF,
    total-options: u10000,
    grant-date: block-height,
    vesting-type: "graded",
    cliff-months: u12,
    total-months: u48
  }
)
```

### Track Vesting Schedules

```clarity
;; Query vesting status
(contract-call? .vesting-schedule get-vested-amount
  {
    grant-id: u1,
    current-block: block-height
  }
)
```

### Exercise Options

```clarity
(contract-call? .exercise exercise-options
  {
    grant-id: u1,
    amount: u1000
  }
)
```

## Smart Contract Architecture

### Core Contracts

**eso-program.clar**
- Manages ESO program creation and configuration
- Tracks program parameters and state
- Enforces program-level rules and permissions

**grant.clar**
- Stores individual grant details
- Manages grant lifecycle (creation, vesting, exercise)
- Tracks grant state transitions

**vesting-schedule.clar**
- Implements vesting calculation logic
- Supports multiple vesting types (cliff, graded, milestone-based)
- Calculates vested/unvested amounts based on time

**exercise.clar**
- Handles option exercise requests
- Verifies exercise eligibility
- Executes token transfers and settlement

**token.clar**
- SIP-010 compliant token contract
- Manages equity token supply and transfers
- Handles token approvals and balances

## Testing

### Run All Tests

```bash
npm run test
```

### Run Tests with Coverage Report

```bash
npm run test:report
```

### Watch Mode (Auto-run tests on file changes)

```bash
npm run test:watch
```

### Run Specific Test File

```bash
npm run test -- tests/grant.test.ts
```

### Test Structure

Tests are organized by contract and include:
- Unit tests for individual functions
- Integration tests for contract interactions
- Edge case and security tests

## Deployment

### Deploy to Devnet

```bash
# Start devnet
clarinet integrate

# Deploy contracts
clarinet deployments apply --network devnet

# View deployment details
clarinet deployments list --network devnet
```

### Deploy to Testnet

```bash
# Update settings/Testnet.toml with your mnemonic
# Then deploy
clarinet deployments apply --network testnet

# Monitor deployment
clarinet deployments list --network testnet
```

### Deploy to Mainnet

```bash
# IMPORTANT: Use a secure method to provide mainnet mnemonic
# Update settings/Mainnet.toml with your mnemonic
# Then deploy
clarinet deployments apply --network mainnet

# Verify deployment
clarinet deployments list --network mainnet
```

### Deployment Checklist

- [ ] All tests passing
- [ ] Smart contracts audited
- [ ] Environment variables configured
- [ ] Sufficient STX for deployment fees
- [ ] Mnemonic securely stored
- [ ] Deployment verified on explorer

## Contributing

We welcome contributions to this project. Please follow these guidelines:

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

### Development Guidelines

- Write tests for all new functionality
- Follow Clarity best practices from CertiK guidelines
- Ensure all tests pass before submitting PR
- Update documentation for significant changes
- Use descriptive commit messages

## Security

### Smart Contract Security

- All smart contracts undergo professional security audits
- Contracts follow Clarity best practices to prevent common vulnerabilities
- Security measures include:
  - Input validation and bounds checking
  - Reentrancy protection
  - Overflow/underflow prevention
  - Access control enforcement

### Audit Status

- [ ] Initial security audit pending
- [ ] Formal verification in progress
- [ ] Bug bounty program (coming soon)

### Reporting Security Issues

If you discover a security vulnerability, please email security@example.com instead of using the issue tracker. Do not disclose the vulnerability publicly until it has been addressed.

## License

This project is licensed under the MIT License - see the LICENSE file for details.

## Contact & Support

### Getting Help

- **Documentation**: See PRD-ESO-Vesting-System.md for detailed specifications
- **Issues**: Report bugs and request features via GitHub Issues
- **Discussions**: Join community discussions on GitHub Discussions
- **Email**: support@example.com

### Community

- **Discord**: [Join our Discord server](https://discord.gg/example)
- **Twitter**: [@ProjectHandle](https://twitter.com/example)
- **Website**: [https://example.com](https://example.com)

### Useful Resources

- [Stacks Documentation](https://docs.stacks.co)
- [Clarity Language Guide](https://docs.stacks.co/clarity)
- [Clarinet Documentation](https://docs.hiro.so/clarinet)
- [Stacks Explorer](https://explorer.stacks.co)
- [Testnet Faucet](https://testnet.faucet.stacks.org)

---

**Last Updated**: October 23, 2025  
**Maintainers**: Development Team  
**Status**: Active Development

