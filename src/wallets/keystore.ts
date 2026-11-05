import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { Wallet, getAddress, hexlify, isAddress, randomBytes, type Provider } from "ethers";
import { SEPOLIA } from "../config";
import { ValidationError, WalletStoreError } from "../errors";
import { WALLET_DEFINITIONS, type WalletId } from "./definitions";

/**
 * On-disk format (git-ignored, chmod 600). Only raw private keys are stored — no
 * mnemonics/seed phrases are ever generated, so there is nothing else to leak.
 */
export interface StoredWallet {
  id: WalletId;
  name: string;
  role: string;
  address: string;
  privateKey: string;
}

export interface WalletFile {
  version: 1;
  network: typeof SEPOLIA.name;
  chainId: string;
  createdAt: string;
  wallets: StoredWallet[];
}

/** Public view of a wallet — safe to print or log. */
export interface PublicWallet {
  id: WalletId;
  name: string;
  role: string;
  address: string;
}

/** A loaded wallet. The private key stays inside the ethers Wallet (non-enumerable in output). */
export interface ManagedWallet extends PublicWallet {
  signer: Wallet;
}

const FILE_MODE = 0o600;
const DIR_MODE = 0o700;
const PRIVATE_KEY_RE = /^0x[0-9a-fA-F]{64}$/;

/** One fresh EOA from 32 bytes of CSPRNG output (retries in the ~2^-128 invalid-key case). */
export function generateRandomWallet(): Wallet {
  for (;;) {
    try {
      return new Wallet(hexlify(randomBytes(32)));
    } catch {
      /* key outside secp256k1 range — astronomically unlikely, just retry */
    }
  }
}

/** Generate exactly four independent wallets with the fixed A–D identities. */
export function generateWalletSet(now = new Date()): WalletFile {
  const wallets: StoredWallet[] = WALLET_DEFINITIONS.map((def) => {
    const w = generateRandomWallet();
    return { id: def.id, name: def.name, role: def.role, address: w.address, privateKey: w.privateKey };
  });
  const file: WalletFile = {
    version: 1,
    network: SEPOLIA.name,
    chainId: SEPOLIA.chainId.toString(),
    createdAt: now.toISOString(),
    wallets,
  };
  validateWalletFile(file);
  return file;
}

/** Structural + cryptographic validation: right IDs, valid keys, key→address matches, all unique. */
export function validateWalletFile(data: unknown): asserts data is WalletFile {
  const fail = (msg: string): never => {
    throw new WalletStoreError(`Invalid wallet file: ${msg}`);
  };
  if (!data || typeof data !== "object") fail("not a JSON object");
  const f = data as Partial<WalletFile>;
  if (f.version !== 1) fail(`unsupported version ${String(f.version)}`);
  if (f.chainId !== SEPOLIA.chainId.toString()) fail(`wallets were created for chain ${String(f.chainId)}`);
  if (!Array.isArray(f.wallets) || f.wallets.length !== WALLET_DEFINITIONS.length) {
    fail(`expected exactly ${WALLET_DEFINITIONS.length} wallets`);
  }
  const addresses = new Set<string>();
  const keys = new Set<string>();
  WALLET_DEFINITIONS.forEach((def, i) => {
    const w = f.wallets![i] as Partial<StoredWallet> | undefined;
    if (!w || w.id !== def.id) fail(`wallet #${i + 1} should have id "${def.id}"`);
    if (typeof w!.privateKey !== "string" || !PRIVATE_KEY_RE.test(w!.privateKey)) {
      fail(`wallet ${def.id} has a malformed private key`);
    }
    if (typeof w!.address !== "string" || !isAddress(w!.address)) fail(`wallet ${def.id} has an invalid address`);
    const derived = new Wallet(w!.privateKey!).address;
    if (derived !== getAddress(w!.address!)) {
      fail(`wallet ${def.id}: stored address does not match its private key`);
    }
    addresses.add(derived);
    keys.add(w!.privateKey!.toLowerCase());
  });
  if (addresses.size !== WALLET_DEFINITIONS.length || keys.size !== WALLET_DEFINITIONS.length) {
    fail("wallets are not unique");
  }
}

export function walletFileExists(file: string): boolean {
  return existsSync(file);
}

export function loadWalletFile(file: string): WalletFile {
  if (!existsSync(file)) {
    throw new WalletStoreError(`No wallets found at ${file}.`, "Run `npm run wallets:init` first.");
  }
  const mode = statSync(file).mode & 0o777;
  if (process.platform !== "win32" && (mode & 0o077) !== 0) {
    // Tighten permissions rather than refusing — but tell the user.
    chmodSync(file, FILE_MODE);
    console.warn(`warning: ${file} was readable by other users (mode ${mode.toString(8)}); reset to 600.`);
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(readFileSync(file, "utf8"));
  } catch (e) {
    throw new WalletStoreError(`Could not parse ${file}: ${(e as Error).message}`);
  }
  validateWalletFile(parsed);
  return parsed;
}

export interface SaveOptions {
  /** Must be true to replace an existing file. The old file is kept as a timestamped backup. */
  overwrite?: boolean;
}

/** Persist wallets with 600 permissions. Refuses to clobber an existing file unless overwrite=true. */
export function saveWalletFile(file: string, data: WalletFile, opts: SaveOptions = {}): { backup?: string } {
  validateWalletFile(data);
  mkdirSync(path.dirname(file), { recursive: true, mode: DIR_MODE });
  let backup: string | undefined;
  if (existsSync(file)) {
    if (!opts.overwrite) {
      throw new WalletStoreError(`Wallet file already exists at ${file}; refusing to overwrite.`,
        "Existing wallets were kept. Use `wallets:init --force` only if you really want new wallets.");
    }
    backup = `${file}.backup-${new Date().toISOString().replace(/[:.]/g, "-")}`;
    renameSync(file, backup);
  }
  // 'wx' = fail if the file appeared in the meantime; never silently overwrite.
  writeFileSync(file, JSON.stringify(data, null, 2) + "\n", { mode: FILE_MODE, flag: "wx" });
  chmodSync(file, FILE_MODE);
  return { backup };
}

export function toPublic(w: StoredWallet | ManagedWallet): PublicWallet {
  return { id: w.id, name: w.name, role: w.role, address: w.address };
}

/** Load the four wallets as signers, optionally connected to a provider. */
export function loadManagedWallets(file: string, provider?: Provider): ManagedWallet[] {
  return loadWalletFile(file).wallets.map((w) => ({
    ...toPublic(w),
    signer: new Wallet(w.privateKey, provider ?? null),
  }));
}

/**
 * Resolve a user-supplied wallet reference: id ("A"), name ("alice"), or one of the
 * four managed addresses. Arbitrary external addresses are rejected on purpose — this
 * environment only moves funds between its own controlled accounts.
 */
export function resolveWallet<T extends PublicWallet>(wallets: T[], ref: string): T {
  const r = ref.trim();
  if (!r) throw new ValidationError("Wallet reference is empty.");
  const byLabel = wallets.find((w) => w.id.toLowerCase() === r.toLowerCase() || w.name.toLowerCase() === r.toLowerCase());
  if (byLabel) return byLabel;
  if (r.startsWith("0x") || r.startsWith("0X")) {
    if (!isAddress(r)) throw new ValidationError(`"${r}" is not a valid Ethereum address (bad length, characters or checksum).`);
    const addr = getAddress(r);
    const match = wallets.find((w) => w.address === addr);
    if (match) return match;
    throw new ValidationError(`${addr} is not one of the four managed wallets.`,
      "Transfers are restricted to wallets A–D. Run `npm run wallets:list` to see them.");
  }
  throw new ValidationError(`Unknown wallet "${r}".`, "Use A/B/C/D, a name (alice, bob, charlie, dana), or a managed address.");
}

export function walletLabel(w: PublicWallet): string {
  return `Wallet ${w.id} (${w.name})`;
}
