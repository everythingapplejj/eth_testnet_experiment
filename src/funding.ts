import type { Provider } from "ethers";

/**
 * Public Sepolia faucets. Availability and requirements (mainnet balance, login, captcha,
 * PoW) change often; the user requests funds manually in a browser. No automation.
 */
export const FAUCETS = [
  { name: "Google Cloud Web3 Faucet", url: "https://cloud.google.com/application/web3/faucet/ethereum/sepolia", note: "Google account" },
  { name: "Alchemy Sepolia Faucet", url: "https://www.alchemy.com/faucets/ethereum-sepolia", note: "Alchemy account; may require small mainnet balance" },
  { name: "Infura / MetaMask Faucet", url: "https://www.infura.io/faucet/sepolia", note: "Infura account" },
  { name: "QuickNode Faucet", url: "https://faucet.quicknode.com/ethereum/sepolia", note: "may require small mainnet balance" },
  { name: "Sepolia PoW Faucet (pk910)", url: "https://sepolia-faucet.pk910.de/", note: "mine in browser; no account" },
  { name: "Chainlink Faucet", url: "https://faucets.chain.link/sepolia", note: "wallet connect + login" },
] as const;

export interface WatchOptions {
  intervalMs?: number;
  timeoutMs?: number;
  onPoll?: (balanceWei: bigint) => void;
  signal?: AbortSignal;
}

/**
 * Poll until the address's balance rises above `baselineWei`. Returns the new balance,
 * or null on timeout/abort. Read-only: it never requests or claims anything.
 */
export async function waitForFunds(
  provider: Provider,
  address: string,
  baselineWei: bigint,
  opts: WatchOptions = {},
): Promise<bigint | null> {
  const intervalMs = opts.intervalMs ?? 15_000;
  const deadline = Date.now() + (opts.timeoutMs ?? 30 * 60_000);
  while (Date.now() < deadline && !opts.signal?.aborted) {
    const bal = await provider.getBalance(address);
    opts.onPoll?.(bal);
    if (bal > baselineWei) return bal;
    await new Promise((r) => setTimeout(r, intervalMs));
  }
  return null;
}
