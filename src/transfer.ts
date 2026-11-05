import { isError, parseEther, type Provider, type TransactionReceipt } from "ethers";
import { SEPOLIA, explorerTxUrl } from "./config";
import { InsufficientFundsError, TransactionFailedError, ValidationError, describeError } from "./errors";
import type { TxHistory, TxRecord, TxStatus } from "./history";
import type { ManagedWallet } from "./wallets/keystore";

const AMOUNT_RE = /^(?:\d+(?:\.\d*)?|\.\d+)$/;

/** Parse a human ETH amount ("0.001") into wei, rejecting anything ambiguous. */
export function parseEthAmount(input: string): bigint {
  const s = String(input ?? "").trim();
  if (!s) throw new ValidationError("Amount is required.");
  if (!AMOUNT_RE.test(s)) {
    throw new ValidationError(`Invalid amount "${s}". Use a positive decimal number of ETH, e.g. 0.001.`);
  }
  const frac = s.split(".")[1] ?? "";
  if (frac.length > 18) throw new ValidationError(`Amount "${s}" has more than 18 decimal places (below 1 wei).`);
  const wei = parseEther(s.startsWith(".") ? `0${s}` : s.endsWith(".") ? `${s}0` : s);
  if (wei <= 0n) throw new ValidationError("Amount must be greater than zero.");
  return wei;
}

function fundingHint(w: ManagedWallet): string {
  return w.id === "A"
    ? "Fund Wallet A from a Sepolia faucet: `npm run wallets:funding`."
    : `Send some ETH to ${w.name} from Wallet A first (e.g. \`npm run wallets:distribute -- --amount 0.01\`).`;
}

export interface TransferPlan {
  from: ManagedWallet;
  to: ManagedWallet;
  valueWei: bigint;
  gasLimit: bigint;
  maxFeePerGas: bigint;
  maxPriorityFeePerGas: bigint;
  /** Upper bound on the fee: gasLimit × maxFeePerGas. Actual fee is usually lower. */
  maxFeeWei: bigint;
  /** value + maxFeeWei — what the sender must hold. */
  maxTotalCostWei: bigint;
  senderBalanceWei: bigint;
  nonce: number;
}

/**
 * Validate a transfer and estimate its cost without signing or sending anything.
 * This is the entire "dry run".
 */
export async function prepareTransfer(
  provider: Provider,
  from: ManagedWallet,
  to: ManagedWallet,
  valueWei: bigint,
): Promise<TransferPlan> {
  if (from.address === to.address) throw new ValidationError("Sender and receiver must be different wallets.");
  if (valueWei <= 0n) throw new ValidationError("Amount must be greater than zero.");

  const [senderBalanceWei, nonce, feeData] = await Promise.all([
    provider.getBalance(from.address),
    provider.getTransactionCount(from.address, "pending"),
    provider.getFeeData(),
  ]);

  const insufficient = () =>
    new InsufficientFundsError(
      `Insufficient funds: ${from.name} has ${formatEtherExact(senderBalanceWei)} ETH but is trying to send ` +
        `${formatEtherExact(valueWei)} ETH plus gas.`,
      fundingHint(from),
    );
  // Check before estimateGas: nodes disagree on how they report an unaffordable estimate
  // (geth says "insufficient funds", reth/erigon may return a bare revert).
  if (senderBalanceWei < valueWei) throw insufficient();

  let gasLimit: bigint;
  try {
    gasLimit = await provider.estimateGas({ from: from.address, to: to.address, value: valueWei });
  } catch (err) {
    if (isError(err, "INSUFFICIENT_FUNDS") || /insufficient funds/i.test(String((err as Error)?.message))) {
      throw insufficient();
    }
    throw err;
  }

  const maxPriorityFeePerGas = feeData.maxPriorityFeePerGas ?? 1_000_000_000n;
  const maxFeePerGas = feeData.maxFeePerGas ?? feeData.gasPrice;
  if (maxFeePerGas == null) throw new TransactionFailedError("RPC node returned no fee data; cannot price the transaction.");

  const maxFeeWei = gasLimit * maxFeePerGas;
  const maxTotalCostWei = valueWei + maxFeeWei;
  const plan: TransferPlan = {
    from, to, valueWei, gasLimit, maxFeePerGas,
    maxPriorityFeePerGas: maxPriorityFeePerGas > maxFeePerGas ? maxFeePerGas : maxPriorityFeePerGas,
    maxFeeWei, maxTotalCostWei, senderBalanceWei, nonce,
  };

  if (senderBalanceWei < maxTotalCostWei) {
    throw new InsufficientFundsError(
      `Insufficient funds: ${from.name} has ${senderBalanceWei} wei but needs up to ${maxTotalCostWei} wei ` +
        `(${valueWei} value + ${maxFeeWei} max gas fee).`,
      fundingHint(from),
    );
  }
  return plan;
}

export interface TransferResult {
  txHash: string;
  status: TxStatus;
  receipt: TransactionReceipt | null;
  explorerUrl: string;
  record: TxRecord;
}

export interface ExecuteOptions {
  confirmations?: number;
  timeoutMs?: number;
  history?: TxHistory;
  onSubmitted?: (hash: string) => void;
}

function baseRecord(plan: TransferPlan): Omit<TxRecord, "status"> {
  return {
    timestamp: new Date().toISOString(),
    chainId: SEPOLIA.chainId.toString(),
    fromWallet: `${plan.from.id} (${plan.from.name})`,
    fromAddress: plan.from.address,
    toWallet: `${plan.to.id} (${plan.to.name})`,
    toAddress: plan.to.address,
    amountEth: formatEtherExact(plan.valueWei),
    amountWei: plan.valueWei.toString(),
    txHash: null,
    nonce: plan.nonce,
    blockNumber: null,
    gasUsed: null,
    effectiveGasPriceWei: null,
    feeWei: null,
  };
}

function formatEtherExact(wei: bigint): string {
  const s = wei.toString().padStart(19, "0");
  const whole = s.slice(0, -18);
  const frac = s.slice(-18).replace(/0+$/, "");
  return frac ? `${whole}.${frac}` : whole;
}

/**
 * Sign locally with the sender's key, broadcast, wait for the receipt, and log every
 * state transition to the history file. Only call after the user has confirmed.
 */
export async function executeTransfer(plan: TransferPlan, opts: ExecuteOptions = {}): Promise<TransferResult> {
  const { history, confirmations = 1, timeoutMs = 180_000 } = opts;
  const signer = plan.from.signer;
  const provider = signer.provider;
  if (!provider) throw new TransactionFailedError("Sender wallet is not connected to a provider.");

  const base = baseRecord(plan);
  let txHash: string;
  try {
    // ethers' Wallet signs the EIP-1559 tx in-process; only the signed bytes are sent to the node.
    const response = await signer.sendTransaction({
      to: plan.to.address,
      value: plan.valueWei,
      gasLimit: plan.gasLimit,
      maxFeePerGas: plan.maxFeePerGas,
      maxPriorityFeePerGas: plan.maxPriorityFeePerGas,
      nonce: plan.nonce,
      chainId: SEPOLIA.chainId,
      type: 2,
    });
    txHash = response.hash;
  } catch (err) {
    const { message } = describeError(err);
    history?.append({ ...base, status: "failed", error: message });
    if (isError(err, "INSUFFICIENT_FUNDS")) throw new InsufficientFundsError(message);
    throw new TransactionFailedError(`Broadcast failed: ${message}`);
  }

  history?.append({ ...base, txHash, status: "pending" });
  opts.onSubmitted?.(txHash);

  let receipt: TransactionReceipt | null;
  try {
    receipt = await provider.waitForTransaction(txHash, confirmations, timeoutMs);
  } catch (err) {
    const status: TxStatus = isError(err, "TIMEOUT") ? "timeout" : "pending";
    const { message } = describeError(err);
    history?.append({ ...base, timestamp: new Date().toISOString(), txHash, status, error: message });
    throw new TransactionFailedError(
      `Transaction ${txHash} was broadcast but not confirmed: ${message}`,
      txHash,
      `Check ${explorerTxUrl(txHash)} — it may still confirm.`,
    );
  }
  if (!receipt) {
    throw new TransactionFailedError(`No receipt returned for ${txHash}.`, txHash);
  }

  const status: TxStatus = receipt.status === 1 ? "success" : "reverted";
  const record: TxRecord = {
    ...base,
    timestamp: new Date().toISOString(),
    txHash,
    status,
    blockNumber: receipt.blockNumber,
    gasUsed: receipt.gasUsed.toString(),
    effectiveGasPriceWei: receipt.gasPrice.toString(),
    feeWei: receipt.fee.toString(),
  };
  history?.append(record);
  return { txHash, status, receipt, explorerUrl: explorerTxUrl(txHash), record };
}
