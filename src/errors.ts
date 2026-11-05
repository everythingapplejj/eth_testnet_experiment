import { isError } from "ethers";

/** Base class for errors whose message is safe and meaningful to show the user. */
export class AppError extends Error {
  constructor(message: string, public readonly hint?: string) {
    super(message);
    this.name = new.target.name;
  }
}

export class ConfigError extends AppError {}
export class RpcConnectionError extends AppError {}
export class WrongNetworkError extends AppError {}
export class WalletStoreError extends AppError {}
export class ValidationError extends AppError {}
export class InsufficientFundsError extends AppError {}
export class TransactionFailedError extends AppError {
  constructor(message: string, public readonly txHash?: string, hint?: string) {
    super(message, hint);
  }
}

/** Translate arbitrary errors (ethers, fetch, fs) into a short user-facing explanation. */
export function describeError(err: unknown): { message: string; hint?: string } {
  if (err instanceof AppError) return { message: err.message, hint: err.hint };

  if (isError(err, "INSUFFICIENT_FUNDS")) {
    return {
      message: "The node rejected the transaction: insufficient funds for value + gas.",
      hint: "Check balances with `npm run wallets:balances` and fund the sender.",
    };
  }
  if (isError(err, "NONCE_EXPIRED") || isError(err, "REPLACEMENT_UNDERPRICED")) {
    return {
      message: `Nonce conflict: ${err.shortMessage}`,
      hint: "Another transaction from this wallet may be pending. Wait for it to confirm and retry.",
    };
  }
  if (isError(err, "TIMEOUT")) {
    return {
      message: "Timed out waiting for the RPC node or for the transaction to confirm.",
      hint: "The transaction may still confirm later — check it on Etherscan.",
    };
  }
  if (isError(err, "CALL_EXCEPTION")) {
    return { message: `Transaction reverted: ${err.shortMessage}` };
  }
  if (isError(err, "SERVER_ERROR") || isError(err, "NETWORK_ERROR")) {
    return {
      message: `RPC error: ${err.shortMessage}`,
      hint: "Verify SEPOLIA_RPC_URL and run `npm run network:status`.",
    };
  }
  if (err instanceof Error) {
    const short = (err as { shortMessage?: string }).shortMessage;
    return { message: short ?? err.message };
  }
  return { message: String(err) };
}
