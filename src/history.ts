import { appendFileSync, existsSync, mkdirSync, readFileSync } from "node:fs";
import path from "node:path";

export type TxStatus = "pending" | "success" | "reverted" | "failed" | "timeout";

/**
 * One experiment transaction record. Contains public data only — never keys.
 * Stored as JSON Lines (one object per line, append-only), which is easy to diff,
 * grep, and load into pandas/R for the research report.
 */
export interface TxRecord {
  timestamp: string;
  chainId: string;
  fromWallet: string; // e.g. "A (Alice)"
  fromAddress: string;
  toWallet: string;
  toAddress: string;
  amountEth: string;
  amountWei: string;
  txHash: string | null;
  nonce: number | null;
  status: TxStatus;
  blockNumber: number | null;
  gasUsed: string | null;
  effectiveGasPriceWei: string | null;
  feeWei: string | null;
  error?: string;
}

export class TxHistory {
  constructor(public readonly file: string) {}

  append(record: TxRecord): void {
    mkdirSync(path.dirname(this.file), { recursive: true });
    appendFileSync(this.file, JSON.stringify(record) + "\n", { mode: 0o644 });
  }

  /** All raw events in file order (a tx may appear as "pending" then "success"). */
  readEvents(): TxRecord[] {
    if (!existsSync(this.file)) return [];
    return readFileSync(this.file, "utf8")
      .split("\n")
      .filter((l) => l.trim())
      .flatMap((line, i) => {
        try {
          return [JSON.parse(line) as TxRecord];
        } catch {
          console.warn(`warning: skipping malformed history line ${i + 1} in ${this.file}`);
          return [];
        }
      });
  }

  /** Latest state per transaction (keyed by hash; hash-less failures are kept as-is). */
  list(): TxRecord[] {
    const out: TxRecord[] = [];
    const indexByHash = new Map<string, number>();
    for (const ev of this.readEvents()) {
      const idx = ev.txHash ? indexByHash.get(ev.txHash) : undefined;
      if (idx !== undefined) {
        out[idx] = ev;
      } else {
        if (ev.txHash) indexByHash.set(ev.txHash, out.length);
        out.push(ev);
      }
    }
    return out;
  }
}
