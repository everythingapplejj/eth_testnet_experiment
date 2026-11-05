import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { parseEther } from "ethers";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { getBalanceReport } from "../src/balances";
import { InsufficientFundsError, TransactionFailedError, ValidationError } from "../src/errors";
import { formatEth } from "../src/format";
import { waitForFunds } from "../src/funding";
import { TxHistory } from "../src/history";
import { executeTransfer, parseEthAmount, prepareTransfer } from "../src/transfer";
import { generateWalletSet, loadManagedWallets, saveWalletFile, type ManagedWallet } from "../src/wallets/keystore";
import { FakeChain, FakeChainProvider } from "./helpers/fakeChain";

describe("amount validation", () => {
  it.each([
    ["0.001", 10n ** 15n],
    ["1", 10n ** 18n],
    [".5", 5n * 10n ** 17n],
    ["0.000000000000000001", 1n],
  ])("parses %s", (input, wei) => expect(parseEthAmount(input)).toBe(wei));

  it.each(["", "0", "0.0", "-1", "abc", "1e-3", "1,5", "0x10", "1.2.3", " ", "NaN", "Infinity", "0.0000000000000000001"])(
    "rejects %j",
    (input) => expect(() => parseEthAmount(input)).toThrow(ValidationError),
  );
});

describe("transfers on a local fake Sepolia chain", () => {
  let chain: FakeChain;
  let provider: FakeChainProvider;
  let wallets: ManagedWallet[];
  let history: TxHistory;
  let A: ManagedWallet, B: ManagedWallet, C: ManagedWallet;

  beforeEach(() => {
    const dir = mkdtempSync(path.join(tmpdir(), "transfer-test-"));
    const file = path.join(dir, "wallets.json");
    saveWalletFile(file, generateWalletSet());
    chain = new FakeChain();
    provider = new FakeChainProvider(chain);
    wallets = loadManagedWallets(file, provider);
    [A, B, C] = wallets as [ManagedWallet, ManagedWallet, ManagedWallet];
    history = new TxHistory(path.join(dir, "data", "tx-history.jsonl"));
    chain.fund(A.address, parseEther("0.05"));
  });
  afterEach(() => provider.destroy());

  it("dry run (prepare) estimates gas and cost without broadcasting", async () => {
    const plan = await prepareTransfer(provider, A, B, parseEther("0.001"));
    expect(plan.gasLimit).toBe(21_000n);
    expect(plan.maxFeeWei).toBe(plan.gasLimit * plan.maxFeePerGas);
    expect(plan.maxTotalCostWei).toBe(parseEther("0.001") + plan.maxFeeWei);
    expect(chain.calls).not.toContain("eth_sendRawTransaction");
    expect(chain.balanceOf(B.address)).toBe(0n);
  });

  it("rejects self-transfers", async () => {
    await expect(prepareTransfer(provider, A, A, 1n)).rejects.toThrow(/different wallets/);
  });

  it("detects insufficient balance before signing", async () => {
    await expect(prepareTransfer(provider, A, B, parseEther("1"))).rejects.toThrow(InsufficientFundsError);
    // Value alone fits but value + gas does not:
    await expect(prepareTransfer(provider, A, B, parseEther("0.05"))).rejects.toThrow(/Insufficient funds/);
    // Unfunded wallet:
    await expect(prepareTransfer(provider, C, B, 1n)).rejects.toThrow(InsufficientFundsError);
    expect(chain.calls).not.toContain("eth_sendRawTransaction");
  });

  it("signs locally, broadcasts, confirms, and logs a successful transfer", async () => {
    const value = parseEther("0.001");
    const plan = await prepareTransfer(provider, A, B, value);
    const res = await executeTransfer(plan, { history, timeoutMs: 5000 });

    expect(res.status).toBe("success");
    expect(res.txHash).toMatch(/^0x[0-9a-f]{64}$/);
    expect(res.explorerUrl).toBe(`https://sepolia.etherscan.io/tx/${res.txHash}`);
    expect(res.receipt!.gasUsed).toBe(21_000n);

    // Chain state reflects the transfer, including the gas fee.
    const fee = res.receipt!.fee;
    expect(chain.balanceOf(B.address)).toBe(value);
    expect(chain.balanceOf(A.address)).toBe(parseEther("0.05") - value - fee);

    // History: one pending event, then a success event; list() collapses to final state.
    expect(history.readEvents().map((e) => e.status)).toEqual(["pending", "success"]);
    const [rec] = history.list();
    expect(rec).toMatchObject({
      fromWallet: "A (Alice)", toWallet: "B (Bob)", fromAddress: A.address, toAddress: B.address,
      amountEth: "0.001", txHash: res.txHash, status: "success", gasUsed: "21000",
      blockNumber: res.receipt!.blockNumber, feeWei: fee.toString(),
    });
    expect(BigInt(rec!.effectiveGasPriceWei!)).toBe(chain.baseFee + chain.priorityFee);
  });

  it("never writes private keys into the transaction history", async () => {
    await executeTransfer(await prepareTransfer(provider, A, B, 1000n), { history });
    const raw = JSON.stringify(history.readEvents()).toLowerCase();
    for (const w of wallets) expect(raw).not.toContain(w.signer.privateKey.slice(2).toLowerCase());
  });

  it("supports chained transfers between any wallets with correct nonces", async () => {
    await executeTransfer(await prepareTransfer(provider, A, B, parseEther("0.01")), { history });
    await executeTransfer(await prepareTransfer(provider, A, C, parseEther("0.01")), { history });
    await executeTransfer(await prepareTransfer(provider, B, C, parseEther("0.002")), { history });
    const report = await getBalanceReport(provider, wallets);
    const byId = Object.fromEntries(report.wallets.map((w) => [w.id, w]));
    expect(byId.A!.nonce).toBe(2);
    expect(byId.B!.nonce).toBe(1);
    expect(byId.C!.balanceWei).toBe(parseEther("0.012"));
    expect(history.list()).toHaveLength(3);
  });

  it("reports reverted transactions as failed", async () => {
    chain.revertNext = true;
    const res = await executeTransfer(await prepareTransfer(provider, A, B, parseEther("0.001")), { history });
    expect(res.status).toBe("reverted");
    expect(chain.balanceOf(B.address)).toBe(0n);
    expect(history.list()[0]!.status).toBe("reverted");
  });

  it("surfaces broadcast rejections (e.g. node-side insufficient funds) and logs them", async () => {
    const plan = await prepareTransfer(provider, A, B, parseEther("0.001"));
    chain.balances.set(A.address, 0n); // funds drained between estimate and send
    await expect(executeTransfer(plan, { history })).rejects.toThrow(/insufficient funds/i);
    expect(history.list()[0]).toMatchObject({ status: "failed", txHash: null });
  });

  it("records a timeout when the tx is never mined", async () => {
    chain.holdReceipts = true;
    const plan = await prepareTransfer(provider, A, B, parseEther("0.001"));
    const err = await executeTransfer(plan, { history, timeoutMs: 200 }).catch((e) => e);
    expect(err).toBeInstanceOf(TransactionFailedError);
    expect(err.txHash).toMatch(/^0x/);
    expect(history.list()[0]!.status).toBe("timeout");
  });
});

describe("balance reporting & funding detection", () => {
  it("reports live balances, nonces and block number for all four wallets", async () => {
    const chain = new FakeChain();
    const provider = new FakeChainProvider(chain);
    const set = generateWalletSet();
    chain.fund(set.wallets[0]!.address, parseEther("0.05"));
    chain.fund(set.wallets[1]!.address, parseEther("0.02"));
    const report = await getBalanceReport(provider, set.wallets);
    expect(report.networkName).toBe("Ethereum Sepolia");
    expect(report.blockNumber).toBe(1000);
    expect(report.wallets.map((w) => formatEth(w.balanceWei, 3))).toEqual(["0.050", "0.020", "0.000", "0.000"]);
    expect(report.wallets.every((w) => w.nonce === 0)).toBe(true);
    // The report must not leak keys.
    expect(JSON.stringify(report, (_, v) => (typeof v === "bigint" ? v.toString() : v))).not.toMatch(/privateKey/);
    provider.destroy();
  });

  it("detects when Wallet A receives faucet funds", async () => {
    const chain = new FakeChain();
    const provider = new FakeChainProvider(chain);
    const a = generateWalletSet().wallets[0]!.address;
    setTimeout(() => chain.fund(a, parseEther("0.1")), 50);
    const bal = await waitForFunds(provider, a, 0n, { intervalMs: 10, timeoutMs: 2000 });
    expect(bal).toBe(parseEther("0.1"));
    provider.destroy();
  });

  it("formatEth truncates without float rounding", () => {
    expect(formatEth(123456789012345678n, 6)).toBe("0.123456");
    expect(formatEth(0n, 3)).toBe("0.000");
    expect(formatEth(10n ** 18n * 5n, 2)).toBe("5.00");
  });
});

describe("formatGwei", () => {
  it("keeps precision for sub-0.001 gwei Sepolia prices", async () => {
    const { formatGwei } = await import("../src/format");
    expect(formatGwei(1_500_000_000n)).toBe("1.5 gwei");
    expect(formatGwei(12_345n)).toBe("0.000012345 gwei");
    expect(formatGwei(2_000_000_000n)).toBe("2 gwei");
  });
});
