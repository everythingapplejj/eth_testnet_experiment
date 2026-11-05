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

All commands run through npm scripts. Pass options after `--`.

| Command | What it does |
|---|---|
| `npm run wallets:init` | Generate wallets A–D if none exist (never overwrites) |
| `npm run wallets:init -- --force` | Regenerate. You must type `overwrite`, and the old file is kept as a backup |
| `npm run wallets:list` | Names, roles, addresses, Etherscan links (offline) |
| `npm run wallets:balances` | Live balance + nonce for all four wallets, network name, block number |
| `npm run wallets:funding [-- --watch]` | Faucet instructions for Wallet A; `--watch` waits for the deposit |
| `npm run wallets:distribute -- --amount 0.01 [--dry-run] [--yes]` | Send the amount from A to each of B, C and D |
| `npm run wallets:transfer -- --from A --to B --amount 0.001 [--dry-run] [--yes]` | Any wallet → any wallet |
| `npm run wallets:history [-- --json] [-- --limit 10]` | Recorded transactions |
| `npm run network:status` | RPC connectivity + chain-ID check |
| `npm run cli -- help` | Usage |

Wallets can be referenced by ID (`A`), name (`alice`, any case), or one of the four managed addresses.
Transfers to addresses outside the four wallets are rejected on purpose.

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
