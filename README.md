# Fund Me: Crowdfunding Smart Contract (Solidity + Foundry)

A crowdfunding contract where anyone can send ETH, as long as the amount is worth at least **$5 USD**. Only the contract owner can withdraw the collected funds. The USD value is calculated with a **Chainlink ETH/USD price feed**.

> **Status:** This is an educational assignment project. It has **not** been independently audited. Do not deploy it with real funds on mainnet.

---

## Table of Contents

1. [How Fund Me works](#how-fund-me-works)
2. [Architecture](#architecture)
3. [Prerequisites](#prerequisites)
4. [Installation](#installation)
5. [Build](#build)
6. [Test](#test)
7. [Local Anvil deployment](#local-anvil-deployment)
8. [Sepolia deployment](#sepolia-deployment)
9. [Environment variables](#environment-variables)
10. [Contract interaction examples](#contract-interaction-examples)
11. [Security considerations](#security-considerations)
12. [Assignment learning outcomes](#assignment-learning-outcomes)
13. [License](#license)

---

## How Fund Me works

1. A user sends ETH to `fund()` (or by a plain transfer to the contract).
2. The contract asks Chainlink for the current ETH price in USD and converts the sent ETH into a USD value.
3. If the USD value is less than `MINIMUM_USD` ($5), the transaction reverts.
4. Otherwise the contract records how much that address has funded and, if it is a new funder, adds the address to a list.
5. The owner can call `withdraw()` or `cheaperWithdraw()` to take the entire balance. Both functions reset all funder records so the next round starts clean.

### Beginner glossary

- **Wei:** the smallest ETH unit. `1 ether = 1e18 wei`.
- **Chainlink price feed:** an on-chain contract that publishes market prices, such as ETH/USD, that other contracts can read.
- **Decimals:** the ETH/USD feed reports price with 8 decimals, so `$2,000` is stored as `2000e8`. The contract converts this to 18 decimals before calculations so all math uses one consistent scale.
- **Custom errors:** named revert reasons such as `FundMe__NotOwner()`. They cost less gas than string messages.
- **Checks-effects-interactions:** check conditions first, update your own state second, and only then call an external address. This ordering helps prevent reentrancy attacks.
- **Reentrancy:** a malicious contract that calls back into yours during a transfer, before your state is updated. `ReentrancyGuard` from OpenZeppelin blocks this.
- **Foundry:** a toolkit for Ethereum development. `forge` builds and tests, `cast` talks to chains, and `anvil` runs a local test chain.

---

## Architecture

```
fund-me/
├── src/
│   ├── FundMe.sol            # Main crowdfunding contract
│   └── PriceConverter.sol    # Reusable Chainlink ETH/USD conversion library
├── script/
│   ├── HelperConfig.s.sol    # Picks the price feed for Sepolia or Anvil
│   ├── DeployFundMe.s.sol    # Deployment script
│   └── Interactions.s.sol    # Fund and withdraw helper scripts
├── test/
│   ├── FundMeTest.t.sol      # Full test suite (unit + fuzz)
│   └── mocks/
│       └── MockV3Aggregator.sol  # Local price feed for tests and Anvil
├── foundry.toml              # Foundry configuration
├── remappings.txt            # Import path mappings
├── .env.example              # Environment variable template
├── .gitignore
├── LICENSE
└── README.md
```

### Contract design

| Component | Responsibility |
|---|---|
| `FundMe` | Accepts funds, tracks funders, enforces owner-only withdrawal |
| `PriceConverter` | Reads the Chainlink feed safely (positive price, complete round, not stale) and converts ETH to USD and back |
| `HelperConfig` | Chooses the Sepolia feed or deploys a mock on Anvil, and rejects unknown chains |
| `MockV3Aggregator` | Lets tests set any price and any timestamp |

### Key functions

| Function | Access | Purpose |
|---|---|---|
| `fund()` | public payable | Contribute at least $5 of ETH |
| `receive()` | external payable | Plain ETH transfers count as funding |
| `withdraw()` | owner | Withdraw everything and reset records |
| `cheaperWithdraw()` | owner | Same result, uses less gas by reading the funder list into memory |
| `getAddressToAmountFunded(address)` | view | Amount an address has funded since the last withdrawal |
| `getFunder(uint256)` | view | Funder at an index |
| `getFunderCount()` | view | Number of unique funders |
| `getOwner()` | view | Owner address |
| `getVersion()` | view | Version of the Chainlink feed |
| `getConversionRate(uint256)` | view | USD value (18 decimals) of an ETH amount in wei |
| `getEntranceFee()` | view | Minimum wei needed to fund (rounded up) |
| `getContractBalance()` | view | Contract ETH balance |

---

## Prerequisites

- **Git**
- **Foundry**, installed with the official installer:

  ```bash
  curl -L https://foundry.paradigm.xyz | bash
  foundryup
  ```

  Then confirm with `forge --version`, `cast --version`, and `anvil --version`.

- For Sepolia: an Alchemy/Infura (or similar) RPC URL, and a **testnet-only** wallet funded with Sepolia ETH from a faucet.

---

## Installation

```bash
git clone <your-repo-url> fund-me
cd fund-me

# Install dependencies into lib/ (not committed to Git)
forge install foundry-rs/forge-std --no-commit
forge install smartcontractkit/chainlink-brownie-contracts --no-commit
forge install OpenZeppelin/openzeppelin-contracts --no-commit

# Copy the environment template (needed only for Sepolia)
cp .env.example .env
```

If you have already initialized Git in the project, `--no-commit` keeps `forge install` from creating its own commits.

---

## Build

```bash
forge fmt          # format code
forge build        # compile
```

---

## Test

```bash
forge test                 # run all tests
forge test -vvv            # verbose output, including traces for failures
forge test --gas-report    # gas usage per function
forge coverage             # line coverage report
```

The tests use a local `MockV3Aggregator`, so they do not need internet access or a live RPC.

---

## Local Anvil deployment

Open a terminal and start a local chain:

```bash
anvil
```

In a second terminal, deploy. Anvil's first default account and key are public test values, not secrets:

```bash
forge script script/DeployFundMe.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
  --broadcast
```

The script deploys a mock price feed at $2,000 and then deploys `FundMe`. Copy the `FundMe` address from the output and set it:

```bash
export FUNDME_ADDRESS=<address printed by the deploy>
```

---

## Sepolia deployment

1. Fill in `.env` (see [Environment variables](#environment-variables)).
2. Load the variables and deploy:

   ```bash
   source .env
   forge script script/DeployFundMe.s.sol \
     --rpc-url $SEPOLIA_RPC_URL \
     --private-key $PRIVATE_KEY \
     --broadcast \
     --verify \
     --etherscan-api-key $ETHERSCAN_API_KEY
   ```

   Omit `--verify` and `--etherscan-api-key` if you do not have an Etherscan key.

3. Copy the printed `FundMe` address into `FUNDME_ADDRESS` in `.env`.

Sepolia uses the Chainlink ETH/USD feed at `0x694AA1769357215DE4FAC081bf1f309aDC325306`. Confirm this address against the official Chainlink documentation before deploying.

---

## Environment variables

| Variable | Required | Purpose |
|---|---|---|
| `SEPOLIA_RPC_URL` | Sepolia only | RPC endpoint for Sepolia |
| `PRIVATE_KEY` | Sepolia only | Deployer key. Use a testnet-only wallet. |
| `ETHERSCAN_API_KEY` | Optional | Contract verification on Etherscan |
| `FUNDME_ADDRESS` | Interactions | Address of the deployed contract |

Secrets must stay in `.env`. The `.gitignore` already excludes `.env`. Never paste a private key into a file that gets committed.

---

## Contract interaction examples

Fund the contract on Anvil with the minimum amount, using the helper script:

```bash
forge script script/Interactions.s.sol:FundFundMe \
  --rpc-url http://127.0.0.1:8545 --broadcast --private-key <any-anvil-key>
```

Check the contract state with `cast`:

```bash
cast call $FUNDME_ADDRESS "getEntranceFee()(uint256)" --rpc-url http://127.0.0.1:8545
cast call $FUNDME_ADDRESS "getFunderCount()(uint256)" --rpc-url http://127.0.0.1:8545
cast call $FUNDME_ADDRESS "getOwner()(address)" --rpc-url http://127.0.0.1:8545
```

Withdraw as the owner (the owner's key must match the deployer's key):

```bash
forge script script/Interactions.s.sol:WithdrawFundMe \
  --rpc-url http://127.0.0.1:8545 --broadcast --private-key <owner-key>
```

Fund manually with `cast`:

```bash
cast send $FUNDME_ADDRESS "fund()" --value 0.01ether \
  --rpc-url http://127.0.0.1:8545 --private-key <funder-key>
```

---

## Security considerations

The following risks were considered in the design and are addressed in the code:

- **Reentrancy:** `withdraw()` and `cheaperWithdraw()` clear all state before sending ETH, and both are protected by OpenZeppelin's `nonReentrant` modifier.
- **Unauthorized withdrawals:** the `onlyOwner` modifier uses a custom error, and the owner is fixed at deployment in an `immutable` variable.
- **Decimal mistakes:** the price feed's decimals are read at runtime and normalized to 18. Feeds with more than 18 decimals are rejected.
- **Invalid price data:** the converter reverts on a zero or negative answer, on an incomplete round (`answeredInRound < roundId`), and on a price older than 3 hours.
- **Zero-value funding:** `fund()` reverts on `msg.value == 0`, and the minimum USD check blocks dust contributions.
- **State consistency:** the funder list is never duplicated, and mappings are reset in the same transaction as the withdrawal, so a failed transfer reverts all changes.
- **Gas:** `cheaperWithdraw()` reads the funder array into memory once.
- **Unknown networks:** `HelperConfig` reverts on any chain other than Sepolia or Anvil, so the deploy script cannot silently use a wrong price feed.

### Known limitations

- **Unbounded loops:** `withdraw()` iterates over all funders. With a very large number of funders, the gas cost could exceed the block gas limit. A production design would use pagination or a pull-payment pattern.
- **Single owner:** the owner is not transferable, and there is no emergency pause.
- **Chainlink dependency:** if the price feed fails, funding stops. The 3-hour staleness window is a judgment call for this project, not a standard value.
- **Not audited.** This project has not been reviewed by an independent security firm. Do not treat it as production-secure.

---

## Assignment learning outcomes

By completing this project you will be able to:

1. Write a Solidity contract with payable functions, mappings, arrays, events, and custom errors.
2. Read external data safely from a Chainlink oracle and handle decimals correctly.
3. Structure a reusable Solidity library and use it with `using ... for`.
4. Write Foundry unit tests, fuzz tests, and revert tests using `vm.prank`, `vm.expectRevert`, `vm.expectEmit`, `vm.warp`, and `vm.deal`.
5. Use Foundry scripts with `vm.startBroadcast` to deploy to local and test networks.
6. Use mocks to test code that depends on external services, so tests run offline.
7. Manage secrets with environment variables and `.gitignore`.
8. Apply security patterns: checks-effects-interactions, `ReentrancyGuard`, and access control.

---

## License

MIT. See [LICENSE](LICENSE).
