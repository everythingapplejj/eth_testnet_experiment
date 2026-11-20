# eth_testnet_experiment

A controlled **Ethereum Sepolia** environment with four independent test wallets, built for a
university blockchain-security research project on ERC-20 approvals, delegated permissions and
wallet-draining vulnerabilities.

**Phase 1 (this repo today):** wallet generation, Sepolia connectivity, balance monitoring,
faucet funding, wallet-to-wallet ETH transfers, and transaction logging.

> ⚠️ These are **disposable research accounts**. Never send real (mainnet) assets to them and never
> import a real wallet's keys. The tool refuses to run against Ethereum Mainnet.

| Wallet | Name    | Role                         |
|--------|---------|------------------------------|
| A      | Alice   | Primary test wallet (funded from faucet) |
| B      | Bob     | Secondary test wallet        |
| C      | Charlie | Security experiment wallet   |
| D      | Dana    | Receiving/observation wallet |

---

## Architecture

TypeScript on Node.js, using [ethers v6](https://docs.ethers.org/v6/). There is no framework: it's a
small CLI over a few focused modules.

```
src/
  cli.ts               Command dispatcher (node:util parseArgs), prompts, output formatting
  config.ts            Sepolia constants, .env loading, env-var parsing, explorer URLs
  network.ts           JSON-RPC provider, chain-ID guard (rejects mainnet/other chains), status
  wallets/
    definitions.ts     The fixed A–D identities
    keystore.ts        Generate / validate / persist / load wallets; resolve "alice"/"B"/0x…
  balances.ts          Consistent balance + nonce snapshot at one block
  transfer.ts          Amount parsing, prepare (validate + gas estimate = dry run), execute
  history.ts           Append-only JSON Lines transaction log
  funding.ts           Faucet list + read-only deposit watcher
  errors.ts            Typed errors + friendly mapping of ethers/RPC errors
test/
  helpers/fakeChain.ts In-memory "Sepolia" JSON-RPC used by tests (real signing, no network)
  *.test.ts            Vitest suites
```

Every command that touches the chain first calls `verifyNetwork()`. That function asks the node for
`eth_chainId` and aborts unless the answer is `11155111`.

---

## Installation

Requirements: **Node.js ≥ 20.12** (uses the built-in `.env` loader) and npm.

```bash
git clone <this repo> && cd eth_testnet_experiment
npm install
cp .env.example .env      # then edit SEPOLIA_RPC_URL
```

## Environment variables

`.env` is git-ignored. `.env.example` contains placeholders only.

| Variable            | Required | Default                  | Purpose |
|---------------------|----------|--------------------------|---------|
| `SEPOLIA_RPC_URL`   | yes (for on-chain commands) | — | Sepolia JSON-RPC endpoint |
| `ILT_ADDRESS`       | for `token:status` unless `--address` is passed | — | Deployed IlliniToken contract address |
| `WALLETS_FILE`      | no | `.wallets/wallets.json`  | Private-key file location |
| `HISTORY_FILE`      | no | `data/tx-history.jsonl`  | Transaction log location |
| `TX_CONFIRMATIONS`  | no | `1`                      | Confirmations to wait for |
| `TX_TIMEOUT_MS`     | no | `180000`                 | Max wait for a receipt |
| `RPC_TIMEOUT_MS`    | no | `15000`                  | Timeout for the initial RPC check |

### Sepolia RPC setup

Pick any Sepolia endpoint:

- **Alchemy:** create an app on Ethereum → Sepolia, then use `https://eth-sepolia.g.alchemy.com/v2/<KEY>`
- **Infura:** create an API key, then use `https://sepolia.infura.io/v3/<KEY>`
- **Public (no key, rate-limited):** `https://ethereum-sepolia-rpc.publicnode.com`

Then verify:

```bash
npm run network:status
```

```
RPC endpoint: https://eth-sepolia.g.alchemy.com/***      ← API keys are redacted in output
Network:      Ethereum Sepolia
Chain ID:     11155111 ✓ (expected 11155111)
Latest block: 12066792
...
RPC connection OK.
```

---

## Commands

The wallet CLI commands run through npm scripts. Pass options after `--`.
Contract deployment and ILT transfers use the Foundry commands shown below.

| Command | What it does |
|---|---|
| `npm run wallets:init` | Generate wallets A–D if none exist (never overwrites) |
| `npm run wallets:init -- --force` | Regenerate. You must type `overwrite`, and the old file is kept as a backup |
| `npm run wallets:list` | Names, roles, addresses, Etherscan links (offline) |
| `npm run wallets:balances` | Live balance + nonce for all four wallets, network name, block number |
| `npm run token:status [-- --address <contract-address>]` | Deployed token metadata, owner, total supply, and ILT balances for all four wallets |
| `npm run wallets:funding [-- --watch]` | Faucet instructions for Wallet A; `--watch` waits for the deposit |
| `npm run wallets:distribute -- --amount 0.01 [--dry-run] [--yes]` | Send the amount from A to each of B, C and D |
| `npm run wallets:transfer -- --from A --to B --amount 0.001 [--dry-run] [--yes]` | Any wallet → any wallet |
| `npm run wallets:history [-- --json] [-- --limit 10]` | Recorded transactions |
| `npm run network:status` | RPC connectivity + chain-ID check |
| `npm run cli -- help` | Usage |

Wallets can be referenced by ID (`A`), name (`alice`, any case), or one of the four managed addresses.
The ETH transfer CLI rejects transfers to addresses outside the four wallets.

### Deploy IlliniToken to Sepolia

Run these commands from the project root, with `SEPOLIA_RPC_URL` configured in `.env` and
Sepolia ETH in Alice's wallet for gas. If `cast` or `forge` is installed but not found, run
`export PATH="$HOME/.foundry/bin:$PATH"` in the terminal.

The `illini-deployer` Foundry account must hold Alice's key. It has already been imported for this
workspace. To configure it on another machine, run `cast wallet import illini-deployer --interactive`,
enter Alice's private key locally at the hidden prompt, and choose a keystore password. The prompt
expects a private key, not a wallet address. Never paste the key into chat or commit it to Git.

Verify the account before deploying:

```bash
cast wallet address --account illini-deployer
```

Enter the keystore password. The expected Alice address for this workspace is
`0xB5B5df9dDa2C771561E8D8e91De0C3f169bde9e4`.

Compile and deploy:

```bash
forge build
forge create contracts/IlliniToken.sol:IlliniToken \
  --rpc-url sepolia \
  --account illini-deployer \
  --broadcast
```

The deployment command sends a transaction and spends Alice's Sepolia ETH for gas. No constructor
arguments are needed. Alice becomes the permanent owner and receives the initial 1,000,000 ILT;
the contract has no ownership-transfer function. Save the `Deployed to:` address and transaction hash.
Running the deployment command again creates a new contract.

The existing deployment for this workspace is
[`0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63`](https://sepolia.etherscan.io/address/0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63).

### Check the deployed IlliniToken

Set `ILT_ADDRESS` in `.env` to the contract address printed under `Deployed to:` after deployment.
For the existing deployment in this workspace, the line is:

```dotenv
ILT_ADDRESS=0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63
```

Use the new address if you redeploy. This is the token contract's address, rather than Alice's wallet
address or the deployment transaction hash. Then run:

```bash
npm run token:status
```

For a one-time address override, use `npm run token:status -- --address <contract-address>`.
The command checks Sepolia and that contract code exists, then reads token details and the A–D
balances at the same block. It does not send transactions or require a Foundry keystore password.
`wallets:balances` continues to show ETH balances; `token:status` shows ILT balances.

### Send ILT from Alice to Bob

For the existing deployment, send **100 ILT** with:

```bash
cast send 0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63 \
  "transfer(address,uint256)" \
  0xe140a6f6b5E903b6FFA92b680154522257dE2da5 \
  100000000000000000000 \
  --rpc-url sepolia \
  --account illini-deployer
```

The first address is the token contract; the second is Bob's wallet. Replace the contract address if
you redeploy. Enter Alice's keystore password when prompted. **This sends a transaction**, moving
100 ILT to Bob and spending Alice's Sepolia ETH for gas. Each successful run sends another 100 ILT.

ILT uses 18 decimals, so the integer amount is `100 × 10^18 = 100000000000000000000` base units.
For 1 ILT, use `1000000000000000000`.

After confirmation, check:

```bash
npm run token:status
```

If this is the first transfer after deployment, Alice should have **999,900 ILT**, Bob **100 ILT**,
and total supply should remain **1,000,000 ILT**. `npm run wallets:transfer` sends ETH;
use the `cast send` command above to transfer ILT. Transfers made with `cast` are visible on Sepolia
Etherscan but are not recorded in the CLI's `wallets:history` log.

### Cast command examples

`cast` is Foundry's command-line tool for interacting with Ethereum. `forge` builds, tests, and
deploys contracts; `cast` reads blockchain data, manages wallets, and sends transactions.
The npm CLI uses the JavaScript library ethers for its blockchain operations.

Run these examples from the project root with `SEPOLIA_RPC_URL` configured in `.env`.
They use the existing IlliniToken deployment; update its address if you redeploy.

**Check Alice's wallet address** (local operation; asks for the keystore password):

```bash
cast wallet address --account illini-deployer
```

**Check Alice's Sepolia ETH balance** (read-only, no gas):

```bash
cast balance 0xB5B5df9dDa2C771561E8D8e91De0C3f169bde9e4 \
  --ether --rpc-url sepolia
```

**Read the token's name** (read-only, no gas):

```bash
cast call 0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63 \
  "name()(string)" \
  --rpc-url sepolia
```

**Read Bob's ILT balance** (read-only, no gas):

```bash
cast call 0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63 \
  "balanceOf(address)(uint256)" \
  0xe140a6f6b5E903b6FFA92b680154522257dE2da5 \
  --rpc-url sepolia
```

The result is in base units. Divide by `10^18` for ILT; for example,
`1000000000000000000` base units equals 1 ILT.

**Send 1 ILT from Alice to Bob** (sends a transaction and costs Alice Sepolia ETH for gas):

```bash
cast send 0x0b103Dae87b0cDAE47a3afA43cb6c9c0770ADe63 \
  "transfer(address,uint256)" \
  0xe140a6f6b5E903b6FFA92b680154522257dE2da5 \
  1000000000000000000 \
  --rpc-url sepolia \
  --account illini-deployer
```

Enter Alice's keystore password when prompted. Each successful run sends another 1 ILT.
After confirmation, see all four wallets' balances in readable ILT amounts:

```bash
npm run token:status
```

### 1. Generate wallets

```bash
npm run wallets:init
npm run wallets:list
```

Each wallet's key is 32 bytes from the OS CSPRNG (`crypto.getRandomValues`). No mnemonic or seed
phrase is created. Keys are saved to `.wallets/wallets.json` (directory `700`, file `600`,
git-ignored). On every load, each key is re-derived and checked against its stored address. Private
keys are never printed.

### 2. Fund Wallet A (faucet)

```bash
npm run wallets:funding            # shows Wallet A's address + faucet links
npm run wallets:funding -- --watch # polls until Wallet A's balance increases (Ctrl+C to stop)
```

Open a faucet in your browser, paste **Wallet A's** address, and request Sepolia ETH:

- Google Cloud Web3 Faucet — https://cloud.google.com/application/web3/faucet/ethereum/sepolia
- Alchemy — https://www.alchemy.com/faucets/ethereum-sepolia
- Infura / MetaMask — https://www.infura.io/faucet/sepolia
- QuickNode — https://faucet.quicknode.com/ethereum/sepolia
- Sepolia PoW Faucet — https://sepolia-faucet.pk910.de/
- Chainlink — https://faucets.chain.link/sepolia

Faucet requirements change often. Some need a login, a captcha, or a small mainnet balance on a
*separate* wallet. This tool does not automate faucets.

Then share the funds with B, C and D:

```bash
npm run wallets:distribute -- --amount 0.01 --dry-run   # check first
npm run wallets:distribute -- --amount 0.01             # type "yes" to broadcast
```

### 3. Transfer ETH between wallets

```bash
# Validate + estimate only. Nothing is signed or sent:
npm run wallets:transfer -- --from alice --to bob --amount 0.001 --dry-run

# Real transfer. Shows the plan, then asks you to type "yes":
npm run wallets:transfer -- --from alice --to bob --amount 0.001

# Interactive (prompts for sender / receiver / amount):
npm run wallets:transfer
```

The transfer flow:

1. Resolve wallets and validate the amount (positive decimal, at most 18 decimals).
2. Check the sender's balance, `estimateGas`, and fetch EIP-1559 fee data.
3. Show gas limit, max fee/gas, **max total cost** (value + gasLimit × maxFeePerGas), sender balance and nonce.
4. Abort if balance < max total cost.
5. Stop here with `--dry-run`. Otherwise require a typed `yes` (or `--yes` for scripted use).
6. Sign locally with the sender's key. Only the signed bytes go to the RPC.
7. Wait for confirmation, then print status, block, gas used, effective gas price, fee and Etherscan URL.
8. Show the refreshed balances of both wallets.

### 4. Transaction history

```bash
npm run wallets:history
npm run wallets:history -- --json > report.json
```

Records are appended to `data/tx-history.jsonl` (JSON Lines, git-ignored), one event per state
change: `pending` → `success` / `reverted` / `timeout`, or `failed` if the broadcast was rejected.
`wallets:history` shows the latest state of each transaction. Fields: timestamp, chain ID, sender and
receiver (label + address), amount (ETH and wei), tx hash, nonce, block number, gas used, effective
gas price, fee, status, and error. Keys are never logged.

To load the log in Python: `pandas.read_json("data/tx-history.jsonl", lines=True)`.

### 5. Checking transactions on Etherscan

- A transaction: `https://sepolia.etherscan.io/tx/<hash>` (printed after every transfer)
- A wallet: `https://sepolia.etherscan.io/address/<address>` (shown by `wallets:list`)

On the tx page, check **Status** (Success/Fail), **Block**, **From/To**, **Value**,
**Transaction Fee**, **Gas Price** and **Gas Usage**. These should match the CLI output and the
history file.

---

## Tests

```bash
npm test          # vitest, ~1 s, fully offline
npm run typecheck # tsc --noEmit
```

The tests never contact a public network or need faucet funds. `test/helpers/fakeChain.ts` is a small
in-memory Sepolia behind a real ethers `JsonRpcProvider`. Transactions are genuinely signed by ethers,
then decoded, signature-recovered and checked for chain ID, nonce and balance before being mined into
a receipt.

The suites cover:

- four-wallet generation
- unique addresses and keys
- key→address derivation, including a known test vector
- persistence across reloads, no-overwrite, and backup on forced regeneration
- 600 file permissions
- chain-ID validation (Sepolia accepted; Mainnet and other chains rejected)
- RPC-unreachable errors and API-key redaction
- amount validation
- insufficient balance, both before signing and when rejected by the node
- successful transfers with balance, gas and fee accounting
- chained transfers with correct nonces
- reverted and timed-out transactions
- history contents, with no keys present
- balance report formatting
- deposit detection

---

## Solidity (Foundry)

Contracts are written in Solidity and built and tested with [Foundry](https://getfoundry.sh).

```
contracts/            Solidity sources          (e.g. TestToken.sol — starter example)
contracts/test/       Foundry tests (*.t.sol)
contracts/script/     Deployment scripts (empty for now)
lib/                  forge-std + OpenZeppelin Contracts v5 (git submodules)
foundry.toml          Compiler 0.8.30, optimizer on, import remappings
out/, cache/          Build output (git-ignored)
```

**One-time setup**

```bash
curl -L https://foundry.paradigm.xyz | bash && foundryup   # installs forge, cast, anvil, chisel
git submodule update --init --recursive                    # fetch lib/ after a fresh clone
```

**Everyday commands**

```bash
npm run sol:build          # forge build: compile; ABI + bytecode land in out/<File>.sol/<Contract>.json
npm run sol:test           # forge test -vv: fast in-memory EVM, no RPC, no gas
forge test --match-test Approve -vvvv    # one test, with full call traces
npm run sol:fmt            # forge fmt
npm run test:all           # TypeScript + Solidity tests
anvil                      # local chain at http://127.0.0.1:8545 (chain ID 31337) with funded dev accounts
chisel                     # Solidity REPL
```

Import OpenZeppelin as `@openzeppelin/contracts/...` and forge-std as `forge-std/...`. In tests, `vm.prank(addr)`
makes the next call come from `addr`, which is how you act as Alice, Bob, Charlie or Dana.

Deploying to Sepolia from the CLI isn't wired up yet (Phase 2). `foundry.toml` already defines an
`rpc_endpoints.sepolia` alias that reads `SEPOLIA_RPC_URL` from `.env`.

---

## IlliniToken Solidity Programming Assignments

> **Implementation status:** Programs 1, 2, 3 and 7 retain their existing implementations.
> Programs 4, 5, 6, 8 and 9 are now implemented in the original `contracts/` files, with
> Foundry tests under `contracts/test/`. See [integration notes and results](docs/assignment-integration.md)
> for constructors, design decisions, compatibility with the existing token/vault/timelock,
> and the controlled approval-security observations.

**Contents:**

- [Project overview](#project-overview)
- [Learning objectives](#learning-objectives)
- [Programming assignments](#programming-assignments)
- [Project structure](#project-structure)
- [Development workflow](#development-workflow)
- [Testing requirements](#testing-requirements)
- [Assignment progress](#assignment-progress)
- [Security disclaimer](#security-disclaimer)

### Project overview

| Item | Value |
|---|---|
| Project name | IlliniToken |
| Token name | IlliniToken |
| Token symbol | ILT |
| Token standard | ERC-20 |
| Initial token supply | 1,000,000 ILT |
| Target network | Ethereum Sepolia (chain ID 11155111) |
| Programming language | Solidity (`^0.8.24`, compiled with 0.8.30) |
| Toolchain | Foundry (`forge`, `anvil`, `cast`), OpenZeppelin Contracts v5 |
| Difficulty | Medium, getting progressively harder |

IlliniToken is a series of nine Solidity programming assignments built around one ERC-20 token, ILT. It
teaches practical Solidity programming, contract-to-contract interaction, token management, and Ethereum
security concepts. Program 1 creates the token; Programs 2–9 build contracts that hold, move, sell, lock,
jointly control, and stress-test that token.

All development and security testing uses **local blockchain environments** (Foundry's in-memory EVM and
`anvil`) or the **dedicated Sepolia test wallets** A–D from this repository. Nothing in this project
involves real assets.

**About token units:** ERC-20 tokens store amounts as integers. With the standard 18 decimals,
1 ILT = 10¹⁸ base units, so 1,000,000 ILT = 1,000,000 × 10¹⁸ base units. All amounts in this document
(e.g. "100 ILT") mean whole tokens and must be converted to base units in code.

### Learning objectives

Completing this project should teach:

1. Solidity programming fundamentals
2. ERC-20 token implementation
3. Smart-contract state management
4. Token transfers and balances
5. Access control and authorization
6. ERC-20 allowances and delegated spending
7. Contract-to-contract interactions
8. Secure token custody and escrow
9. Time-dependent smart-contract logic
10. Multisignature authorization
11. Ethereum wallet security
12. Automated smart-contract testing

### Programming assignments

| # | File | Topic | Difficulty |
|---|---|---|---|
| 1 | `IlliniToken.sol` | ERC-20 cryptocurrency | ⭐ Easy |
| 2 | `TokenFaucet.sol` | Token distribution | ⭐⭐ Easy–Medium |
| 3 | `TokenVault.sol` | Token storage | ⭐⭐ Medium |
| 4 | `TokenSpender.sol` | Delegated token spending | ⭐⭐ Medium |
| 5 | `TokenMarketplace.sol` | Token marketplace | ⭐⭐⭐ Medium |
| 6 | `TokenEscrow.sol` | Buyer–seller escrow | ⭐⭐⭐ Medium–Hard |
| 7 | `TokenTimelock.sol` | Time-locked tokens | ⭐⭐⭐ Medium–Hard |
| 8 | `MultiSigTreasury.sol` | Multisignature treasury | ⭐⭐⭐⭐ Hard |
| 9 | `ApprovalSecurityLab.sol` | ERC-20 approval security | ⭐⭐⭐⭐ Hard |

Programs 2–9 all work with the ILT token from Program 1. Their constructors should take the token's
address and store it as an `IERC20` reference.

**Pattern used by Programs 2–9:** for a contract to pull tokens *from* a user, the user first calls
`approve(contract, amount)` on the token. The contract then calls `transferFrom(user, address(this), amount)`.
To send tokens *out*, the contract calls `transfer(recipient, amount)`. Consider OpenZeppelin's `SafeERC20`
(`safeTransfer` / `safeTransferFrom`) so that a failed token transfer always reverts.

---

#### Program 1: `IlliniToken.sol` — ERC-20 cryptocurrency

**Difficulty:** ⭐ Easy

**Objective.** Create the ERC-20 token IlliniToken (ILT) that the rest of the project uses.

**Functional requirements**

1. Name `IlliniToken`, symbol `ILT`, 18 decimals.
2. Mint an initial supply of exactly 1,000,000 ILT at deployment, to the deployer (administrator).
3. Any holder can transfer ILT to another address. Transfers that exceed the sender's balance revert.
4. Anyone can query any address's balance.
5. Only the administrator can mint new ILT. Mint calls from any other account revert.
6. A holder can burn (destroy) their own ILT, which reduces their balance and the total supply.
7. `totalSupply()` always equals initial supply + total minted − total burned.
8. Emit standard ERC-20 `Transfer` events for transfers, mints (from `address(0)`) and burns (to `address(0)`).

**Expected functions**

| Function | Purpose |
|---|---|
| `balanceOf(account)` | ILT balance of an account |
| `transfer(to, amount)` | Send ILT from the caller |
| `mint(to, amount)` | Administrator-only: create new ILT |
| `burn(amount)` | Destroy the caller's own ILT |
| `totalSupply()` | Total ILT in existence |

You may build on OpenZeppelin's `ERC20`. It already provides `balanceOf`, `transfer`, `totalSupply` and the
events, but **no public `mint` or `burn`**. Add those yourself, using `Ownable` (or `AccessControl`) for the
administrator restriction and optionally `ERC20Burnable`.

**Key Solidity concepts:** contract inheritance, constructors, `msg.sender`, access-control modifiers,
`decimals` and base units, events, the ERC-20 interface.

**Suggested test cases**

- [ ] Name, symbol, and decimals are correct.
- [ ] Deployer holds 1,000,000 ILT and `totalSupply()` equals 1,000,000 ILT.
- [ ] A transfer moves the correct amount and emits `Transfer`.
- [ ] Negative: a transfer larger than the balance reverts.
- [ ] Administrator can mint, and `totalSupply()` increases.
- [ ] Negative/authorization: a non-administrator calling `mint` reverts.
- [ ] Burn reduces both the balance and `totalSupply()`.
- [ ] Negative: burning more than the balance reverts.

**Completion checklist**

- [ ] Contract implemented
- [ ] Compiles with `npm run sol:build`
- [ ] ≥ 5 tests written, including negative and authorization tests
- [ ] All tests pass
- [ ] Accounting and access control reviewed

---

#### Program 2: `TokenFaucet.sol` — Token distribution

**Difficulty:** ⭐⭐ Easy–Medium

**Objective.** Build a faucet that gives out free ILT, with a per-wallet cooldown.

**Functional requirements**

1. Each request transfers exactly 100 ILT to the caller.
2. Each wallet may request at most once per 24 hours. A wallet's first request is always allowed.
3. A request during the cooldown reverts with a clear error.
4. A request reverts if the faucet holds less than 100 ILT.
5. Record each wallet's last successful request timestamp.
6. Anyone can deposit ILT into the faucet (via `approve` + `transferFrom`).
7. `getRemainingTime(user)` returns 0 if the user can request now, otherwise the seconds left.
8. `getFaucetBalance()` returns the faucet's current ILT balance.

**Expected functions**

| Function | Purpose |
|---|---|
| `requestTokens()` | Send 100 ILT to the caller if allowed |
| `depositTokens(amount)` | Pull ILT from the caller into the faucet |
| `getRemainingTime(user)` | Seconds until the user may request again |
| `getFaucetBalance()` | ILT held by the faucet |

**Key Solidity concepts:** `mapping`, `block.timestamp`, time units (`24 hours`), `require` / custom errors,
the approve + `transferFrom` deposit pattern, holding tokens in a contract.

**Suggested test cases**

- [ ] First request gives the caller exactly 100 ILT.
- [ ] Negative: a second request within 24 hours reverts.
- [ ] A request succeeds again after `vm.warp` past 24 hours.
- [ ] `getRemainingTime` decreases over time and reaches 0.
- [ ] Negative: a request reverts when the faucet holds less than 100 ILT.
- [ ] A deposit increases `getFaucetBalance()`.
- [ ] Two different wallets have independent cooldowns.

**Completion checklist**

- [ ] Contract implemented
- [ ] Compiles with `npm run sol:build`
- [ ] ≥ 5 tests written, including cooldown and empty-faucet negative tests
- [ ] All tests pass
- [ ] Time logic and accounting reviewed

---

#### Program 3: `TokenVault.sol` — Token storage

**Difficulty:** ⭐⭐ Medium

**Objective.** Build a vault where users deposit ILT and later withdraw only their own tokens.

**Functional requirements**

1. Users deposit ILT (via `approve` + `transferFrom`). Zero-amount deposits revert.
2. Track each user's deposited balance separately.
3. Users withdraw part or all of their own deposit.
4. A withdrawal larger than the caller's deposit reverts.
5. No function lets one user withdraw another user's tokens.
6. Track the total of all deposits. At all times, total deposits = sum of user deposits ≤ the vault's ILT balance.
7. Update internal balances **before** transferring tokens out (checks-effects-interactions).
8. Emit events for deposits and withdrawals.

**Expected functions**

| Function | Purpose |
|---|---|
| `deposit(amount)` | Move ILT from the caller into the vault |
| `withdraw(amount)` | Return ILT from the caller's deposit |
| `getDepositBalance(user)` | A user's deposited amount |
| `getTotalDeposits()` | Sum of all deposits |

**Key Solidity concepts:** per-user accounting with `mapping`, checks-effects-interactions,
reentrancy awareness, events, invariants.

**Suggested test cases**

- [ ] A deposit updates the user's balance, the total, and the vault's token balance.
- [ ] A partial withdrawal returns the correct ILT.
- [ ] Negative: withdrawing more than deposited reverts.
- [ ] Negative/authorization: user B cannot withdraw user A's deposit.
- [ ] Multiple users' deposits are tracked independently and the total is correct.
- [ ] Negative: depositing without enough allowance reverts.
- [ ] Deposit and withdrawal events are emitted.

**Completion checklist**

- [ ] Contract implemented
- [ ] Compiles with `npm run sol:build`
- [ ] ≥ 5 tests written, including cross-user negative tests
- [ ] All tests pass
- [ ] Accounting invariant reviewed

---

#### Program 4: `TokenSpender.sol` — Delegated token spending

**Difficulty:** ⭐⭐ Medium

**Objective.** Build a payment contract that collects ILT users have authorized through ERC-20 allowances.

**`transfer` vs. `approve` vs. `transferFrom`**

| Function | Called by | Effect |
|---|---|---|
| `transfer(to, amount)` | Token holder | Moves the caller's own tokens directly to `to`. |
| `approve(spender, amount)` | Token holder | Moves no tokens. Records that `spender` may move up to `amount` of the caller's tokens. Overwrites any previous allowance. |
| `transferFrom(from, to, amount)` | The approved spender | Moves `amount` from `from` to `to` and reduces the allowance. Reverts if the allowance or `from`'s balance is too small. |

With `transferFrom`, the token holder does **not** sign the transaction that moves their tokens. They
authorized it in advance with `approve`. That is the foundation of DeFi, and of approval-based attacks
(Program 9).

**Functional requirements**

1. Users call `approve(TokenSpender, amount)` on the ILT token themselves. The spender cannot grant itself an allowance.
2. `spendTokens(from, amount)` collects `amount` ILT from `from` into a recipient you define (the contract or a fixed payee).
3. Payments above the current allowance revert.
4. Payments above `from`'s balance revert.
5. Record each successful payment (e.g. total paid per user and/or an event).
6. Decide **who may call `spendTokens`**: only the payer, only an operator, or anyone. Document the choice and
   its security consequences, then test that unauthorized callers are rejected.
7. `checkAllowance(user)` and `checkBalance(user)` report the user's allowance to this contract and ILT balance.

**Expected functions**

| Function | Purpose |
|---|---|
| `spendTokens(from, amount)` | Collect an authorized payment |
| `checkAllowance(user)` | Remaining allowance from `user` to this contract |
| `checkBalance(user)` | `user`'s ILT balance |

**Key Solidity concepts:** ERC-20 allowances, contract-to-contract calls through `IERC20`, `SafeERC20`,
access control, events.

**Suggested test cases**

- [ ] A payment within the allowance succeeds, and the allowance decreases by the amount.
- [ ] Negative: a payment without any approval reverts.
- [ ] Negative: a payment exceeding the allowance reverts.
- [ ] Negative: a payment exceeding the balance (with a large allowance) reverts.
- [ ] Negative/authorization: an unauthorized caller cannot trigger payments.
- [ ] Payment records and events are correct.
- [ ] After the user calls `approve(spender, 0)`, payments revert.

**Completion checklist**

- [x] Contract implemented
- [x] Compiles with `npm run sol:build`
- [x] ≥ 5 tests written, including allowance, balance and authorization negatives
- [x] All tests pass
- [x] Caller-authorization decision documented and reviewed

---

#### Program 5: `TokenMarketplace.sol` — Token marketplace

**Difficulty:** ⭐⭐⭐ Medium

**Objective.** Build a marketplace that sells virtual products for ILT.

**Functional requirements**

1. Only the marketplace owner can add products and update prices.
2. Each product has a unique ID, a name, a price in ILT, and a stock count.
3. Users buy a product by paying its price in ILT (via allowance). Payments go to the owner or the contract, as you choose.
4. A purchase checks that the buyer's balance and allowance cover the price.
5. A successful purchase reduces stock by one.
6. Buying a nonexistent product, or one with zero stock, reverts.
7. Every purchase emits an event with the buyer, product ID, and price paid.
8. `getProduct(id)` returns the product's details.

**Expected functions**

| Function | Purpose |
|---|---|
| `addProduct(name, price, stock)` | Owner-only: register a product |
| `updateProductPrice(id, newPrice)` | Owner-only: change a price |
| `buyProduct(id)` | Pay ILT and receive one unit |
| `getProduct(id)` | Read product details |

**Key Solidity concepts:** `struct`, `mapping(uint256 => struct)`, ID counters, existence checks,
owner-only functions, events with `indexed` parameters, payments via allowance.

**Suggested test cases**

- [ ] The owner adds a product, and `getProduct` returns the correct data.
- [ ] Negative/authorization: a non-owner cannot add products or change prices.
- [ ] A purchase moves the correct ILT, reduces stock, and emits the purchase event.
- [ ] Negative: buying a nonexistent product reverts.
- [ ] Negative: buying an out-of-stock product reverts.
- [ ] Negative: buying without enough allowance or balance reverts.
- [ ] A price update applies to later purchases.

**Completion checklist**

- [x] Contract implemented
- [x] Compiles with `npm run sol:build`
- [x] ≥ 5 tests written, including stock, existence and payment negatives
- [x] All tests pass
- [x] Payment flow and stock accounting reviewed

---

#### Program 6: `TokenEscrow.sol` — Buyer–seller escrow

**Difficulty:** ⭐⭐⭐ Medium–Hard

**Objective.** Build an escrow that holds a buyer's ILT until delivery is confirmed or a refund applies.

**Functional requirements**

1. A buyer creates an escrow naming a seller and an amount. Creating it transfers the ILT into the contract.
2. Each escrow has an ID and a status, e.g. `Funded → Released` or `Funded → Refunded`.
3. Funds stay locked in the contract until release or refund.
4. Only the buyer can confirm delivery, which releases the funds to the seller.
5. Define precise refund conditions and document them. A common rule: the buyer may get a refund if delivery
   has not been confirmed by a deadline set at creation.
6. An escrow can be settled only once. Double release, double refund, or release after refund all revert.
7. Only the escrow's own buyer or seller can act on it, and only in the ways the rules allow.
8. `getEscrowStatus(id)` returns the escrow's state.

**Expected functions**

| Function | Purpose |
|---|---|
| `createEscrow(seller, amount, …)` | Fund a new escrow |
| `confirmDelivery(id)` | Buyer releases funds to the seller |
| `requestRefund(id)` | Return funds to the buyer if refund conditions hold |
| `getEscrowStatus(id)` | Current state of an escrow |

**Key Solidity concepts:** `enum` state machines, `struct`s, role checks per record, time conditions,
checks-effects-interactions, preventing double settlement.

**Suggested test cases**

- [ ] Creating an escrow moves ILT into the contract with status `Funded`.
- [ ] The buyer confirms delivery: the seller receives the funds and the status becomes `Released`.
- [ ] Negative: confirming twice reverts.
- [ ] Negative/authorization: the seller or a stranger cannot confirm delivery.
- [ ] A refund succeeds when its conditions are met (e.g. after the deadline via `vm.warp`).
- [ ] Negative: a refund before its conditions are met reverts.
- [ ] Negative: a refund after release, or a release after refund, reverts.

**Completion checklist**

- [x] Contract implemented
- [x] Refund conditions written down
- [x] Compiles with `npm run sol:build`
- [x] ≥ 5 tests written, covering every state transition and invalid transition
- [x] All tests pass
- [x] State machine and authorization reviewed

---

#### Program 7: `TokenTimelock.sol` — Time-locked tokens

**Difficulty:** ⭐⭐⭐ Medium–Hard

**Objective.** Lock ILT for a beneficiary until a set time.

**Functional requirements**

1. A depositor locks an amount of ILT, naming a beneficiary and an unlock timestamp in the future.
2. Reject zero amounts, the zero address as beneficiary, and unlock times not in the future.
3. Withdrawals before the unlock time revert.
4. After the unlock time, only the beneficiary can withdraw, and each lock can be withdrawn only once.
5. Multiple locks can exist at once, including several for the same beneficiary, each with its own ID.
6. `getLockInfo(id)` returns the depositor, beneficiary, amount, unlock time, and withdrawn status.
7. Emit events when tokens are locked and withdrawn.

**Expected functions**

| Function | Purpose |
|---|---|
| `lockTokens(beneficiary, amount, unlockTime)` | Create a lock and pull in ILT |
| `withdrawLockedTokens(id)` | Beneficiary claims an expired lock |
| `getLockInfo(id)` | Read a lock's details |

**Key Solidity concepts:** `block.timestamp`, `vm.warp` in tests, `struct` arrays or mappings keyed by ID,
input validation, single-use claims.

**Suggested test cases**

- [ ] Locking moves ILT into the contract and stores the correct lock info.
- [ ] Negative: withdrawing before the unlock time reverts.
- [ ] The beneficiary can withdraw at or after the unlock time.
- [ ] Negative/authorization: a non-beneficiary (including the depositor) cannot withdraw.
- [ ] Negative: withdrawing the same lock twice reverts.
- [ ] Negative: an unlock time in the past is rejected.
- [ ] Multiple locks are independent.

**Completion checklist**

- [ ] Contract implemented
- [ ] Compiles with `npm run sol:build`
- [ ] ≥ 5 tests written, including time-boundary tests
- [ ] All tests pass
- [ ] Time logic and accounting reviewed

---

#### Program 8: `MultiSigTreasury.sol` — Multisignature treasury

**Difficulty:** ⭐⭐⭐⭐ Hard

**Objective.** Build an ILT treasury controlled by three owners, where any transfer needs approval from at
least two of them.

**Functional requirements**

1. The constructor sets exactly three distinct, non-zero owner addresses.
2. Only owners can propose a transfer (recipient + amount). Each proposal gets an ID.
3. Only owners can approve a proposal. Each owner can approve a given proposal at most once.
4. A proposal can be executed once it has approvals from at least 2 distinct owners.
5. A proposal can be executed only once.
6. Proposals, approvals, or executions from non-owners revert.
7. Execution reverts if the treasury doesn't hold enough ILT.
8. `getApprovalCount(id)` returns the number of distinct approvals.
9. Emit events for proposals, approvals, and executions.

Decide whether proposing counts as the proposer's approval, and document it.

**Expected functions**

| Function | Purpose |
|---|---|
| `proposeTransfer(to, amount)` | Owner-only: create a proposal |
| `approveTransfer(id)` | Owner-only: approve a proposal once |
| `executeTransfer(id)` | Send ILT once the threshold is met |
| `getApprovalCount(id)` | Distinct approvals so far |

**Key Solidity concepts:** multiple roles, nested mappings (`mapping(uint256 => mapping(address => bool))`),
thresholds, replay/double-execution prevention, constructor validation.

**Suggested test cases**

- [ ] The constructor sets the three owners. Negative: duplicate or zero owners revert.
- [ ] An owner proposes, and the proposal is stored correctly.
- [ ] Negative/authorization: a non-owner cannot propose or approve.
- [ ] Negative: the same owner approving twice reverts (or does not double-count).
- [ ] Negative: execution with only one approval reverts.
- [ ] Execution with two approvals transfers the ILT.
- [ ] Negative: executing the same proposal twice reverts.

**Completion checklist**

- [x] Contract implemented
- [x] Compiles with `npm run sol:build`
- [x] ≥ 5 tests written, covering the threshold, duplicates, and re-execution
- [x] All tests pass
- [x] Authorization and threshold logic reviewed

---

#### Program 9: `ApprovalSecurityLab.sol` — ERC-20 approval security

**Difficulty:** ⭐⭐⭐⭐ Hard

**Objective.** Use a controlled lab contract to study how ERC-20 allowances work, and how they can be
abused, using only test tokens and your own wallets.

**Functional requirements**

1. Show legitimate delegated spending: a user approves the lab, and the lab moves exactly the approved amount.
2. Show that a spender with an allowance can send the approved tokens to **any** recipient it chooses, not
   just where the user expected. This is the core of approval-based wallet draining.
3. Show that an insufficient allowance causes `transferFrom` to revert.
4. Show approval revocation: after `approve(lab, 0)`, further transfers revert.
5. Compare a limited allowance (e.g. 50 ILT) with an unlimited one (`type(uint256).max`). Observe how much each
   exposes, and note that OpenZeppelin v5 does not decrease an unlimited allowance after spending.
6. Record observed results: allowance before/after, balances before/after, and whether the call succeeded,
   via events and/or written notes.
7. Run all experiments only between developer-controlled accounts (test addresses, or wallets A–D on Sepolia)
   and ILT test tokens.

**Expected functions**

| Function | Purpose |
|---|---|
| `executeApprovedTransfer(from, to, amount)` | Move `from`'s tokens to `to` using the lab's allowance |
| `checkAllowance(owner)` | Allowance from `owner` to the lab |

**Key Solidity concepts:** allowance semantics, `type(uint256).max`, the trust model of approved spenders,
revocation, events as an experiment log, security analysis.

**Suggested test cases**

- [ ] Legitimate spend within the allowance succeeds, and balances and allowance update correctly.
- [ ] Redirect demo: an approved transfer to a third address succeeds without the owner signing it.
- [ ] Negative: a transfer above the allowance reverts.
- [ ] Negative: a transfer after revocation (`approve(lab, 0)`) reverts.
- [ ] Limited allowance: exposure is capped at the approved amount.
- [ ] Unlimited allowance: the entire balance, including tokens received later, is exposed until revoked.
- [ ] Events record each experiment's before/after state.

**Completion checklist**

- [x] Contract implemented
- [x] Compiles with `npm run sol:build`
- [x] ≥ 5 tests written, covering the legitimate, redirect, revocation, and limited/unlimited cases
- [x] All tests pass
- [x] Observations written up (what an approval actually authorizes, and why revocation matters)

---

### Project structure

The repository root is the project root:

```text
eth_testnet_experiment/           (IlliniToken project root)
├── contracts/
│   ├── IlliniToken.sol           Program 1 — ILT ERC-20 token (implemented)
│   ├── TokenFaucet.sol           Program 2 — 100 ILT per wallet per 24 h (implemented)
│   ├── TokenVault.sol            Program 3 — per-user deposits & withdrawals (implemented)
│   ├── TokenSpender.sol          Program 4 — allowance-based payments (implemented)
│   ├── TokenMarketplace.sol      Program 5 — products priced in ILT (implemented)
│   ├── TokenEscrow.sol           Program 6 — buyer/seller escrow (implemented)
│   ├── TokenTimelock.sol         Program 7 — time-locked ILT (implemented)
│   ├── MultiSigTreasury.sol      Program 8 — 2-of-3 owner treasury (implemented)
│   ├── ApprovalSecurityLab.sol   Program 9 — allowance security experiments (implemented)
│   ├── TestToken.sol             Foundry setup example (not an assignment)
│   ├── script/                   Deployment scripts (empty)
│   └── test/                     Solidity tests (*.t.sol): assignment tests go here
│       └── TestToken.t.sol       Example test for TestToken
├── test/
│   ├── README.md                 Testing requirements + per-program test checklist
│   └── *.test.ts                 Phase 1 wallet CLI tests (TypeScript)
├── src/                          Phase 1 four-wallet Sepolia CLI (TypeScript)
├── lib/                          forge-std, OpenZeppelin Contracts (git submodules)
├── foundry.toml                  Foundry configuration
└── README.md                     This document
```

### Development workflow

For each assignment, in order:

1. **Read** the assignment section above.
2. **Implement** the contract in its file under `contracts/`.
3. **Compile**: `npm run sol:build`.
4. **Write tests** in `contracts/test/<Contract>.t.sol`.
5. **Test expected behavior**: the main success paths.
6. **Test invalid operations**: reverts, wrong callers, limits, double actions.
7. **Review** authorization and token accounting. Who can call what? Do balances always add up?
8. **Mark the assignment completed** in [Assignment progress](#assignment-progress).
9. **Continue** to the next assignment.

Optionally, deploy a finished contract to a local `anvil` chain, then to Sepolia using the test wallets.

### Testing requirements

Each assignment should eventually include:

- At least **five** automated test cases
- At least **one negative test** (an operation that must revert)
- **Authorization tests** where applicable
- **Balance and accounting checks**
- **Event checks** where applicable

Tests are written with Foundry in `contracts/test/` and run with `npm run sol:test`. See
[`test/README.md`](test/README.md) for details and a per-program checklist.

### Assignment progress

Programs 1, 2, 3 and 7 already have implementations and regression tests on the base branch.
Their original checklist entries below are retained; this contribution completes Programs 4, 5, 6, 8 and 9.

- [ ] Program 1 — IlliniToken.sol
- [ ] Program 2 — TokenFaucet.sol
- [ ] Program 3 — TokenVault.sol
- [x] Program 4 — TokenSpender.sol
- [x] Program 5 — TokenMarketplace.sol
- [x] Program 6 — TokenEscrow.sol
- [ ] Program 7 — TokenTimelock.sol
- [x] Program 8 — MultiSigTreasury.sol
- [x] Program 9 — ApprovalSecurityLab.sol

### Security disclaimer

- **Educational only.** These contracts are learning exercises.
- **Not audited.** No contract in this project has had a professional security review.
- **No monetary value.** ILT and Sepolia ETH are test assets with no intended monetary value.
- **No real assets.** Do not use these contracts to hold real assets without a proper security review.
- **Controlled experiments only.** Security experiments, especially Program 9, must involve only accounts,
  contracts, and tokens controlled by the developer. Never target third-party wallets or contracts.
- **Protect keys.** Never commit private keys, mnemonics, or seed phrases. `.wallets/` and `.env` are
  git-ignored.

---

## Security precautions

- **Never commit keys.** `.wallets/`, `.env`, and `data/` are git-ignored. Before committing, check with `git status` and `git check-ignore -v .wallets/wallets.json`.
- Keys are stored **unencrypted** but owner-only (`chmod 600`), on the assumption that these are
  disposable testnet accounts on your own machine. Don't put this repo in a synced or shared folder,
  and don't copy the key file anywhere.
- Keys never leave the process. Signing is local, and the RPC only receives signed transactions and public addresses.
- The tool hard-refuses Ethereum Mainnet (chain ID 1) and any chain other than 11155111.
- RPC URLs are redacted in output, so API keys don't end up in screenshots or logs.
- Overwriting wallets requires `--force` **and** typing `overwrite`. The previous file is preserved as `wallets.json.backup-<timestamp>`.
- Never fund these addresses with real assets, and never import a personal wallet's key.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `SEPOLIA_RPC_URL is not set` | `cp .env.example .env` and fill it in |
| `Refusing to run: … Ethereum Mainnet` | Your URL points at mainnet. Use the Sepolia variant of the endpoint |
| `Unexpected network: chain ID …` | Same: the endpoint isn't Sepolia |
| `authentication failed` | Wrong or expired API key in the URL |
| `rate-limiting` | Public endpoints throttle; use an Alchemy/Infura key |
| `Could not connect` / `timed out` | Check internet/VPN/firewall; raise `RPC_TIMEOUT_MS` |
| `No wallets found` | Run `npm run wallets:init` |
| `Invalid wallet file: … does not match` | The key file was edited or corrupted. Restore from a backup |
| `Insufficient funds` | Fund A from a faucet and distribute; keep some ETH for gas |
| `Nonce conflict` | A previous tx from that wallet is still pending; wait, then retry |
| Tx `timeout` in history | It may still confirm. Open the printed Etherscan link |
| Debug details | Prefix any command with `DEBUG=1` to print stack traces |

---

## Roadmap (not implemented yet)

The modules are built so later phases can plug in:

- **Phase 2:** deploy a custom ERC-20 token to Sepolia.
- **Phase 3:** distribute test tokens among A–D.
- **Phase 4:** deploy an experiment spender contract and demonstrate `approve`/`transferFrom`.
- **Phase 5:** reproduce unauthorized-transfer scenarios using permissions deliberately granted between these controlled accounts.
- **Phase 6:** collect traces, allowance changes, balances and gas usage for the report.

Building blocks for those phases already exist:

- `loadManagedWallets()` returns ethers `Wallet` signers that can call contracts.
- `verifyNetwork()` guards every connection.
- `TxHistory` can gain record types for contract calls.
- `FakeChain` can be swapped for a local devnet (e.g. Anvil) when contract tests are needed.

