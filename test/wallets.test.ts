import { mkdtempSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { Wallet, isAddress } from "ethers";
import { beforeEach, describe, expect, it } from "vitest";
import { WalletStoreError, ValidationError } from "../src/errors";
import { WALLET_DEFINITIONS } from "../src/wallets/definitions";
import {
  generateWalletSet, loadManagedWallets, loadWalletFile, resolveWallet, saveWalletFile, validateWalletFile,
} from "../src/wallets/keystore";

let dir: string;
let file: string;
beforeEach(() => {
  dir = mkdtempSync(path.join(tmpdir(), "wallets-test-"));
  file = path.join(dir, ".wallets", "wallets.json");
});

describe("wallet generation", () => {
  it("generates exactly four wallets with the A–D identities", () => {
    const set = generateWalletSet();
    expect(set.wallets).toHaveLength(4);
    expect(set.wallets.map((w) => [w.id, w.name, w.role])).toEqual(
      WALLET_DEFINITIONS.map((d) => [d.id, d.name, d.role]),
    );
    expect(set.chainId).toBe("11155111");
  });

  it("gives every wallet a unique address and a unique private key", () => {
    const set = generateWalletSet();
    expect(new Set(set.wallets.map((w) => w.address)).size).toBe(4);
    expect(new Set(set.wallets.map((w) => w.privateKey)).size).toBe(4);
    set.wallets.forEach((w) => expect(isAddress(w.address)).toBe(true));
  });

  it("produces independent wallets across runs (no deterministic seed)", () => {
    const a = generateWalletSet().wallets.map((w) => w.address);
    const b = generateWalletSet().wallets.map((w) => w.address);
    expect(a.some((x) => b.includes(x))).toBe(false);
  });

  it("stores no mnemonic / seed phrase", () => {
    const json = JSON.stringify(generateWalletSet());
    expect(json).not.toMatch(/mnemonic|phrase|seed/i);
  });
});

describe("private key → address derivation", () => {
  it("matches a known secp256k1 test vector", () => {
    // Private key 1 is the canonical test vector; its address is well known.
    const w = new Wallet("0x" + "0".repeat(63) + "1");
    expect(w.address).toBe("0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf");
  });

  it("every generated address derives from its own private key", () => {
    for (const w of generateWalletSet().wallets) {
      expect(new Wallet(w.privateKey).address).toBe(w.address);
    }
  });

  it("each loaded wallet signs with its own key (independent signing)", async () => {
    saveWalletFile(file, generateWalletSet());
    const wallets = loadManagedWallets(file);
    for (const w of wallets) {
      const sig = await w.signer.signMessage("phase-1");
      const { verifyMessage } = await import("ethers");
      expect(verifyMessage("phase-1", sig)).toBe(w.address);
    }
  });

  it("rejects a file whose address does not match its key", () => {
    const set = generateWalletSet();
    set.wallets[1]!.address = set.wallets[2]!.address;
    expect(() => validateWalletFile(set)).toThrow(/does not match/);
  });
});

describe("persistence", () => {
  it("round-trips wallets across a simulated restart", () => {
    const set = generateWalletSet();
    saveWalletFile(file, set);
    const reloaded = loadWalletFile(file); // fresh read from disk
    expect(reloaded).toEqual(set);
    expect(loadManagedWallets(file).map((w) => w.address)).toEqual(set.wallets.map((w) => w.address));
  });

  it("writes the key file with owner-only permissions", () => {
    saveWalletFile(file, generateWalletSet());
    if (process.platform !== "win32") expect(statSync(file).mode & 0o777).toBe(0o600);
  });

  it("refuses to overwrite existing wallets without explicit confirmation", () => {
    const original = generateWalletSet();
    saveWalletFile(file, original);
    expect(() => saveWalletFile(file, generateWalletSet())).toThrow(WalletStoreError);
    expect(loadWalletFile(file)).toEqual(original);
  });

  it("with overwrite=true, keeps a backup of the old wallets", () => {
    const original = generateWalletSet();
    saveWalletFile(file, original);
    const { backup } = saveWalletFile(file, generateWalletSet(), { overwrite: true });
    expect(backup).toBeDefined();
    expect(JSON.parse(readFileSync(backup!, "utf8"))).toEqual(original);
    expect(readdirSync(path.dirname(file))).toHaveLength(2);
  });

  it("gives a helpful error when no wallets exist yet", () => {
    const err = (() => { try { loadWalletFile(file); } catch (e) { return e as WalletStoreError; } })();
    expect(err).toBeInstanceOf(WalletStoreError);
    expect(err!.message).toMatch(/No wallets found/);
    expect(err!.hint).toMatch(/wallets:init/);
  });

  it("rejects a corrupted wallet file", () => {
    saveWalletFile(file, generateWalletSet());
    writeFileSync(file, "{not json");
    expect(() => loadWalletFile(file)).toThrow(WalletStoreError);
  });
});

describe("resolveWallet", () => {
  const wallets = generateWalletSet().wallets;
  it("accepts id, name (any case) and managed address", () => {
    expect(resolveWallet(wallets, "a").name).toBe("Alice");
    expect(resolveWallet(wallets, "BOB").id).toBe("B");
    expect(resolveWallet(wallets, wallets[2]!.address.toLowerCase()).id).toBe("C");
  });
  it("rejects malformed and unmanaged addresses", () => {
    expect(() => resolveWallet(wallets, "0x1234")).toThrow(ValidationError);
    expect(() => resolveWallet(wallets, Wallet.createRandom().address)).toThrow(/not one of the four/);
    expect(() => resolveWallet(wallets, "eve")).toThrow(/Unknown wallet/);
  });
});
