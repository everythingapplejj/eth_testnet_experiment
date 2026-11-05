import { existsSync } from "node:fs";
import path from "node:path";
import { ConfigError } from "./errors";

/** Static facts about the only network this tool is allowed to talk to. */
export const SEPOLIA = {
  name: "sepolia",
  displayName: "Ethereum Sepolia",
  chainId: 11155111n,
  currency: "SepoliaETH",
  explorer: "https://sepolia.etherscan.io",
} as const;

/** Chain IDs we explicitly refuse, with a reason (mainnet gets a dedicated message). */
export const FORBIDDEN_CHAINS: Record<string, string> = {
  "1": "Ethereum Mainnet",
};

export interface AppConfig {
  rpcUrl: string | undefined;
  walletsFile: string;
  historyFile: string;
  confirmations: number;
  txTimeoutMs: number;
  rpcTimeoutMs: number;
}

let envLoaded = false;

/** Load `.env` (if present) using Node's built-in loader — no extra dependency. */
export function loadDotEnv(cwd = process.cwd()): void {
  if (envLoaded) return;
  envLoaded = true;
  const file = path.join(cwd, ".env");
  if (existsSync(file)) process.loadEnvFile(file);
}

function intFromEnv(env: NodeJS.ProcessEnv, key: string, fallback: number, min: number): number {
  const raw = env[key]?.trim();
  if (!raw) return fallback;
  const n = Number(raw);
  if (!Number.isInteger(n) || n < min) {
    throw new ConfigError(`${key} must be an integer >= ${min} (got "${raw}").`);
  }
  return n;
}

export function getConfig(env: NodeJS.ProcessEnv = process.env, cwd = process.cwd()): AppConfig {
  const rpcUrl = env.SEPOLIA_RPC_URL?.trim() || undefined;
  return {
    rpcUrl,
    walletsFile: path.resolve(cwd, env.WALLETS_FILE?.trim() || ".wallets/wallets.json"),
    historyFile: path.resolve(cwd, env.HISTORY_FILE?.trim() || "data/tx-history.jsonl"),
    confirmations: intFromEnv(env, "TX_CONFIRMATIONS", 1, 1),
    txTimeoutMs: intFromEnv(env, "TX_TIMEOUT_MS", 180_000, 1_000),
    rpcTimeoutMs: intFromEnv(env, "RPC_TIMEOUT_MS", 15_000, 500),
  };
}

export function explorerTxUrl(hash: string): string {
  return `${SEPOLIA.explorer}/tx/${hash}`;
}

export function explorerAddressUrl(address: string): string {
  return `${SEPOLIA.explorer}/address/${address}`;
}
