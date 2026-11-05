import type { Provider } from "ethers";
import { SEPOLIA } from "./config";
import type { PublicWallet } from "./wallets/keystore";

export interface WalletBalance extends PublicWallet {
  balanceWei: bigint;
  nonce: number;
}

export interface BalanceReport {
  networkName: string;
  chainId: bigint;
  blockNumber: number;
  wallets: WalletBalance[];
}

/**
 * Read live balances and nonces for every wallet, pinned to one block so the
 * snapshot is consistent. Caller must have run verifyNetwork() first.
 */
export async function getBalanceReport(provider: Provider, wallets: PublicWallet[]): Promise<BalanceReport> {
  const blockNumber = await provider.getBlockNumber();
  const rows = await Promise.all(
    wallets.map(async (w) => {
      const [balanceWei, nonce] = await Promise.all([
        provider.getBalance(w.address, blockNumber),
        provider.getTransactionCount(w.address, blockNumber),
      ]);
      return { id: w.id, name: w.name, role: w.role, address: w.address, balanceWei, nonce };
    }),
  );
  return { networkName: SEPOLIA.displayName, chainId: SEPOLIA.chainId, blockNumber, wallets: rows };
}
