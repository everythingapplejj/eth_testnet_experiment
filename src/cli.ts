#!/usr/bin/env node
import { createInterface } from "node:readline/promises";
import { parseArgs } from "node:util";
import { formatUnits, type JsonRpcProvider } from "ethers";
import { getBalanceReport } from "./balances";
import { SEPOLIA, explorerAddressUrl, getConfig, loadDotEnv, type AppConfig } from "./config";
import { AppError, ValidationError, describeError } from "./errors";
import { formatEth, formatGwei } from "./format";
import { FAUCETS, waitForFunds } from "./funding";
import { TxHistory } from "./history";
import { createProvider, getNetworkStatus, redactRpcUrl, verifyNetwork } from "./network";
import { executeTransfer, parseEthAmount, prepareTransfer, type TransferPlan } from "./transfer";
import { getTokenReport, resolveTokenAddress } from "./token";
import { FUNDING_WALLET_ID, WALLET_DEFINITIONS } from "./wallets/definitions";
import {
  generateWalletSet, loadManagedWallets, loadWalletFile, resolveWallet, saveWalletFile,
  walletFileExists, walletLabel, toPublic, type ManagedWallet, type PublicWallet,
} from "./wallets/keystore";

// ---------------------------------------------------------------------------- helpers

async function ask(question: string): Promise<string> {
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  try {
    return (await rl.question(question)).trim();
  } finally {
    rl.close();
  }
}

/** Explicit confirmation: the user must type the exact word. `--yes` counts as explicit. */
async function confirm(word: string, prompt: string, assumeYes = false): Promise<boolean> {
  if (assumeYes) return true;
  if (!process.stdin.isTTY) {
    throw new AppError("Confirmation required but stdin is not interactive.", "Re-run in a terminal, or pass --yes.");
  }
  return (await ask(`${prompt} Type "${word}" to continue: `)) === word;
}

interface Ctx {
  config: AppConfig;
  provider: JsonRpcProvider;
  wallets: ManagedWallet[];
  history: TxHistory;
}

/** Load config + wallets, connect, and verify we are on Sepolia before doing anything else. */
async function connect(): Promise<Ctx> {
  const config = getConfig();
  const provider = createProvider(config);
  await verifyNetwork(provider, { timeoutMs: config.rpcTimeoutMs });
  const wallets = loadManagedWallets(config.walletsFile, provider);
  return { config, provider, wallets, history: new TxHistory(config.historyFile) };
}

function printWallet(w: PublicWallet): void {
  console.log(`${walletLabel(w)} — ${w.role}`);
  console.log(`  Address: ${w.address}`);
}

async function printBalances(ctx: Ctx, only?: PublicWallet[]): Promise<void> {
  const report = await getBalanceReport(ctx.provider, only ?? ctx.wallets);
  console.log(`Network: ${report.networkName} (chain ID ${report.chainId})`);
  console.log(`Block:   ${report.blockNumber}\n`);
  for (const w of report.wallets) {
    console.log(walletLabel(w));
    console.log(`  Address: ${w.address}`);
    console.log(`  Balance: ${formatEth(w.balanceWei)} ETH`);
    console.log(`  Nonce:   ${w.nonce}`);
    console.log();
  }
}

function printPlan(plan: TransferPlan): void {
  console.log(`Transfer: ${walletLabel(plan.from)} → ${walletLabel(plan.to)}`);
  console.log(`  From:            ${plan.from.address}`);
  console.log(`  To:              ${plan.to.address}`);
  console.log(`  Amount:          ${formatEth(plan.valueWei, 18).replace(/0+$/, "").replace(/\.$/, "")} ETH`);
  console.log(`  Gas limit:       ${plan.gasLimit}`);
  console.log(`  Max fee/gas:     ${formatGwei(plan.maxFeePerGas)} (priority ${formatGwei(plan.maxPriorityFeePerGas)})`);
  console.log(`  Max gas fee:     ${formatEth(plan.maxFeeWei, 9)} ETH`);
  console.log(`  Max total cost:  ${formatEth(plan.maxTotalCostWei, 9)} ETH`);
  console.log(`  Sender balance:  ${formatEth(plan.senderBalanceWei, 9)} ETH`);
  console.log(`  Nonce:           ${plan.nonce}`);
  console.log(`  Network:         ${SEPOLIA.displayName} (chain ID ${SEPOLIA.chainId})`);
}

async function runTransfer(ctx: Ctx, plan: TransferPlan): Promise<boolean> {
  const result = await executeTransfer(plan, {
    history: ctx.history,
    confirmations: ctx.config.confirmations,
    timeoutMs: ctx.config.txTimeoutMs,
    onSubmitted: (hash) => {
      console.log(`\nBroadcast. Tx hash: ${hash}`);
      console.log(`Waiting for ${ctx.config.confirmations} confirmation(s)…`);
    },
  });
  const r = result.receipt!;
  console.log(`\nStatus:              ${result.status === "success" ? "SUCCESS" : "REVERTED"}`);
  console.log(`Block:               ${r.blockNumber}`);
  console.log(`Gas used:            ${r.gasUsed}`);
  console.log(`Effective gas price: ${formatGwei(r.gasPrice)}`);
  console.log(`Fee paid:            ${formatEth(r.fee, 9)} ETH`);
  console.log(`Etherscan:           ${result.explorerUrl}\n`);
  return result.status === "success";
}

// ---------------------------------------------------------------------------- commands

type Values = Record<string, string | boolean | undefined>;

const commands: Record<string, { usage: string; run: (v: Values) => Promise<void> }> = {
  "wallets:init": {
    usage: "wallets:init [--force]   Generate wallets A–D (refuses to overwrite unless --force + typed confirmation)",
    async run(v) {
      const { walletsFile } = getConfig();
      if (walletFileExists(walletsFile)) {
        const existing = loadWalletFile(walletsFile);
        if (!v.force) {
          console.log(`Wallets already exist at ${walletsFile} (created ${existing.createdAt}). Nothing changed.\n`);
          existing.wallets.forEach(printWallet);
          return;
        }
        console.log("WARNING: this replaces ALL FOUR wallets. Any Sepolia ETH on the old addresses");
        console.log("will only be reachable via the backup file that will be created.\n");
        if (!(await confirm("overwrite", "Regenerate wallets?"))) {
          console.log("Aborted. Existing wallets kept.");
          return;
        }
      }
      const set = generateWalletSet();
      const { backup } = saveWalletFile(walletsFile, set, { overwrite: Boolean(v.force) });
      if (backup) console.log(`Old wallets backed up to ${backup}`);
      console.log(`Generated ${set.wallets.length} wallets → ${walletsFile} (permissions 600, git-ignored)\n`);
      set.wallets.forEach(printWallet);
      console.log("\nPrivate keys were NOT printed. Next: `npm run wallets:funding`.");
    },
  },

  "wallets:list": {
    usage: "wallets:list              Show wallet labels and public addresses (offline)",
    async run() {
      const file = loadWalletFile(getConfig().walletsFile);
      file.wallets.forEach((w) => {
        printWallet(w);
        console.log(`  Explorer: ${explorerAddressUrl(w.address)}`);
      });
    },
  },

  "wallets:balances": {
    usage: "wallets:balances          Live Sepolia balances + nonces for all wallets",
    async run() {
      await printBalances(await connect());
    },
  },

  "token:status": {
    usage: "token:status [--address <contract-address>]   Deployed IlliniToken details and ILT balances for A–D",
    async run(v) {
      const address = resolveTokenAddress(typeof v.address === "string" ? v.address : process.env.ILT_ADDRESS);
      const config = getConfig();
      const wallets = loadWalletFile(config.walletsFile).wallets.map(toPublic);
      const provider = createProvider(config);
      try {
        await verifyNetwork(provider, { timeoutMs: config.rpcTimeoutMs });
        const report = await getTokenReport(provider, address, wallets);
        console.log(`Network:      ${SEPOLIA.displayName} (chain ID ${SEPOLIA.chainId})`);
        console.log(`Block:        ${report.blockNumber}`);
        console.log(`Contract:     ${report.address} (deployed)`);
        console.log(`Token:        ${report.name} (${report.symbol})`);
        console.log(`Decimals:     ${report.decimals}`);
        console.log(`Owner:        ${report.owner}`);
        console.log(`Total supply: ${formatUnits(report.totalSupply, report.decimals)} ${report.symbol}`);
        console.log(`Explorer:     ${explorerAddressUrl(report.address)}\n`);
        for (const w of report.wallets) {
          console.log(walletLabel(w));
          console.log(`  Address: ${w.address}`);
          console.log(`  Balance: ${formatUnits(w.balance, report.decimals)} ${report.symbol}\n`);
        }
      } finally {
        provider.destroy();
      }
    },
  },

  "wallets:funding": {
    usage: "wallets:funding [--watch] [--timeout <minutes>]   Faucet instructions; --watch waits for Wallet A to be funded",
    async run(v) {
      const config = getConfig();
      const a = loadWalletFile(config.walletsFile).wallets.find((w) => w.id === FUNDING_WALLET_ID)!;
      console.log(`Fund ${walletLabel(a)} with Sepolia test ETH (no real value).\n`);
      console.log(`  Address: ${a.address}\n`);
      console.log("1. Open one of these public faucets in your browser:");
      for (const f of FAUCETS) console.log(`   - ${f.name}: ${f.url}  (${f.note})`);
      console.log("2. Paste Wallet A's address above and request Sepolia ETH (0.01–0.1 is plenty).");
      console.log("3. Wait for the faucet transaction to confirm (usually < 1 min).");
      console.log(`   Watch it here: ${explorerAddressUrl(a.address)}`);
      console.log("4. Run `npm run wallets:funding -- --watch` to detect the deposit, then");
      console.log("   `npm run wallets:distribute -- --amount 0.01` to share it with B, C and D.");
      console.log("\nNever send real (mainnet) ETH to these addresses.");

      if (!v.watch) return;
      const ctx = await connect();
      const minutes = v.timeout ? Number(v.timeout) : 30;
      if (!Number.isFinite(minutes) || minutes <= 0) throw new ValidationError("--timeout must be a positive number of minutes.");
      const baseline = await ctx.provider.getBalance(a.address);
      console.log(`\nCurrent balance: ${formatEth(baseline)} ETH. Watching for an increase (Ctrl+C to stop, ${minutes} min max)…`);
      const bal = await waitForFunds(ctx.provider, a.address, baseline, {
        timeoutMs: minutes * 60_000,
        onPoll: (b) => process.stdout.write(`  ${new Date().toLocaleTimeString()}  ${formatEth(b)} ETH\r`),
      });
      console.log();
      if (bal === null) console.log("No deposit detected before timeout.");
      else console.log(`Funds received! Wallet A balance: ${formatEth(bal)} ETH`);
    },
  },

  "wallets:distribute": {
    usage: "wallets:distribute --amount <eth> [--dry-run] [--yes]   Send <eth> from Wallet A to each of B, C, D",
    async run(v) {
      const ctx = await connect();
      const valueWei = parseEthAmount(String(v.amount ?? ""));
      const from = ctx.wallets.find((w) => w.id === FUNDING_WALLET_ID)!;
      const recipients = ctx.wallets.filter((w) => w.id !== FUNDING_WALLET_ID);
      const total = valueWei * BigInt(recipients.length);
      // Validate the first leg in full and check A can afford all three legs (+fees).
      const first = await prepareTransfer(ctx.provider, from, recipients[0]!, valueWei);
      const needed = total + first.maxFeeWei * BigInt(recipients.length);
      console.log(`Distribute ${formatEth(valueWei, 6)} ETH from ${walletLabel(from)} to ${recipients.map((r) => r.name).join(", ")}`);
      console.log(`  Total value:        ${formatEth(total, 9)} ETH`);
      console.log(`  Max total incl gas: ${formatEth(needed, 9)} ETH`);
      console.log(`  Wallet A balance:   ${formatEth(first.senderBalanceWei, 9)} ETH`);
      if (first.senderBalanceWei < needed) {
        throw new ValidationError("Wallet A cannot fund all three transfers plus gas.", "Use a smaller --amount or get more faucet ETH.");
      }
      if (v["dry-run"]) {
        console.log("\nDry run — nothing was signed or broadcast.");
        return;
      }
      if (!(await confirm("yes", "\nBroadcast 3 transactions to Sepolia?", Boolean(v.yes)))) {
        console.log("Aborted. Nothing was sent.");
        return;
      }
      for (const to of recipients) {
        const plan = await prepareTransfer(ctx.provider, from, to, valueWei);
        console.log();
        printPlan(plan);
        if (!(await runTransfer(ctx, plan))) throw new AppError(`Transfer to ${to.name} reverted; stopping.`);
      }
      await printBalances(ctx);
    },
  },

  "wallets:transfer": {
    usage: "wallets:transfer --from <A|alice|0x..> --to <B|bob|0x..> --amount <eth> [--dry-run] [--yes]",
    async run(v) {
      const ctx = await connect();
      const choices = ctx.wallets.map((w) => `${w.id}=${w.name}`).join(", ");
      const interactive = process.stdin.isTTY;
      const need = async (key: string, label: string): Promise<string> => {
        if (typeof v[key] === "string" && v[key]) return v[key] as string;
        if (!interactive) throw new ValidationError(`--${key} is required.`);
        return ask(`${label}: `);
      };
      const from = resolveWallet(ctx.wallets, await need("from", `Sender (${choices})`));
      const to = resolveWallet(ctx.wallets, await need("to", `Receiver (${choices})`));
      const valueWei = parseEthAmount(await need("amount", "Amount in ETH"));

      const plan = await prepareTransfer(ctx.provider, from, to, valueWei);
      printPlan(plan);
      if (v["dry-run"]) {
        console.log("\nDry run — validation and gas estimation passed. Nothing was signed or broadcast.");
        return;
      }
      if (!(await confirm("yes", "\nSign and broadcast this transaction to Sepolia?", Boolean(v.yes)))) {
        console.log("Aborted. Nothing was sent.");
        return;
      }
      await runTransfer(ctx, plan);
      console.log("Updated balances:");
      await printBalances(ctx, [from, to]);
    },
  },

  "wallets:history": {
    usage: "wallets:history [--json] [--limit <n>]   Show recorded experiment transactions",
    async run(v) {
      const history = new TxHistory(getConfig().historyFile);
      let rows = history.list();
      if (v.limit) rows = rows.slice(-Number(v.limit));
      if (v.json) {
        console.log(JSON.stringify(rows, null, 2));
        return;
      }
      if (!rows.length) {
        console.log(`No transactions recorded yet (${history.file}).`);
        return;
      }
      for (const r of rows) {
        console.log(`${r.timestamp}  ${r.status.toUpperCase()}`);
        console.log(`  ${r.fromWallet} → ${r.toWallet}: ${r.amountEth} ETH`);
        if (r.txHash) console.log(`  Tx:    ${r.txHash}\n         ${SEPOLIA.explorer}/tx/${r.txHash}`);
        if (r.blockNumber != null) console.log(`  Block: ${r.blockNumber}   Gas used: ${r.gasUsed}   Gas price: ${formatGwei(BigInt(r.effectiveGasPriceWei ?? 0))}`);
        if (r.error) console.log(`  Error: ${r.error}`);
        console.log();
      }
      console.log(`${rows.length} transaction(s). Raw log: ${history.file}`);
    },
  },

  "network:status": {
    usage: "network:status            Check RPC connectivity and that the chain ID is Sepolia",
    async run() {
      const config = getConfig();
      console.log(`RPC endpoint: ${redactRpcUrl(config.rpcUrl)}`);
      const provider = createProvider(config);
      const s = await getNetworkStatus(provider, config.rpcTimeoutMs);
      console.log(`Network:      ${s.networkName}`);
      console.log(`Chain ID:     ${s.chainId} ✓ (expected ${SEPOLIA.chainId})`);
      console.log(`Latest block: ${s.blockNumber}`);
      if (s.gasPriceWei != null) console.log(`Gas price:    ${formatGwei(s.gasPriceWei)}`);
      if (s.clientVersion) console.log(`Client:       ${s.clientVersion}`);
      console.log(`Explorer:     ${SEPOLIA.explorer}`);
      console.log("\nRPC connection OK.");
    },
  },
};

function printHelp(): void {
  console.log("Sepolia four-wallet testnet environment (Phase 1)\n");
  console.log("Usage: npm run <command> [-- options]\n");
  for (const c of Object.values(commands)) console.log(`  ${c.usage}`);
  console.log(`\nWallets: ${WALLET_DEFINITIONS.map((d) => `${d.id}=${d.name}`).join(", ")}`);
}

export async function main(argv = process.argv.slice(2)): Promise<number> {
  loadDotEnv();
  const [name, ...rest] = argv;
  if (!name || name === "help" || name === "--help" || name === "-h") {
    printHelp();
    return 0;
  }
  const cmd = commands[name];
  if (!cmd) {
    console.error(`Unknown command "${name}".\n`);
    printHelp();
    return 1;
  }
  try {
    const { values } = parseArgs({
      args: rest,
      strict: true,
      options: {
        force: { type: "boolean" },
        watch: { type: "boolean" },
        timeout: { type: "string" },
        from: { type: "string" },
        to: { type: "string" },
        amount: { type: "string" },
        address: { type: "string" },
        "dry-run": { type: "boolean" },
        yes: { type: "boolean", short: "y" },
        json: { type: "boolean" },
        limit: { type: "string" },
      },
    });
    await cmd.run(values);
    return 0;
  } catch (err) {
    const { message, hint } = describeError(err);
    console.error(`\nError: ${message}`);
    if (hint) console.error(`Hint:  ${hint}`);
    if (process.env.DEBUG && err instanceof Error) console.error(err.stack);
    return 1;
  }
}

main().then((code) => process.exit(code));
