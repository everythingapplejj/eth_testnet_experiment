import {
  JsonRpcProvider, Network, Transaction, getAddress, keccak256, toBeHex, toUtf8Bytes,
  type JsonRpcPayload, type JsonRpcResult,
} from "ethers";

/**
 * A tiny in-memory "Sepolia" that speaks just enough JSON-RPC for ethers v6.
 *
 * It is NOT a mock of our code: transactions are really signed by ethers, then decoded
 * here with signature recovery, nonce/chain-ID/balance checks, and auto-mined into a
 * block with a real receipt. This lets the test suite exercise the full send path
 * without faucet funds or any network access.
 */
export class FakeChain {
  balances = new Map<string, bigint>();
  nonces = new Map<string, number>();
  blockNumber = 1000;
  baseFee = 1_000_000_000n; // 1 gwei
  priorityFee = 100_000_000n; // 0.1 gwei
  receipts = new Map<string, Record<string, unknown>>();
  txs = new Map<string, Record<string, unknown>>();
  /** Make the next mined tx revert (status 0) to test failure reporting. */
  revertNext = false;
  /** Hold mined txs back (never produce a receipt) to test timeouts. */
  holdReceipts = false;
  calls: string[] = [];

  constructor(public chainId: bigint = 11155111n) {}

  fund(address: string, wei: bigint): void {
    const a = getAddress(address);
    this.balances.set(a, (this.balances.get(a) ?? 0n) + wei);
  }
  balanceOf(address: string): bigint {
    return this.balances.get(getAddress(address)) ?? 0n;
  }

  private block(n = this.blockNumber) {
    const hash = keccak256(toUtf8Bytes(`block-${n}`));
    return {
      hash, parentHash: keccak256(toUtf8Bytes(`block-${n - 1}`)), number: toBeHex(n),
      timestamp: toBeHex(1_700_000_000 + n * 12), nonce: "0x0000000000000000", difficulty: "0x0",
      gasLimit: toBeHex(30_000_000), gasUsed: "0x0", miner: "0x" + "00".repeat(20), extraData: "0x",
      baseFeePerGas: toBeHex(this.baseFee), transactions: [], stateRoot: hash, receiptsRoot: hash,
    };
  }

  handle(method: string, params: unknown[]): unknown {
    this.calls.push(method);
    switch (method) {
      case "eth_chainId": return toBeHex(this.chainId);
      case "net_version": return this.chainId.toString();
      case "web3_clientVersion": return "FakeChain/1.0";
      case "eth_blockNumber": return toBeHex(this.blockNumber);
      case "eth_getBlockByNumber": return this.block();
      case "eth_gasPrice": return toBeHex(this.baseFee + this.priorityFee);
      case "eth_maxPriorityFeePerGas": return toBeHex(this.priorityFee);
      case "eth_getBalance": return toBeHex(this.balanceOf(params[0] as string));
      case "eth_getTransactionCount": return toBeHex(this.nonces.get(getAddress(params[0] as string)) ?? 0);
      case "eth_estimateGas": {
        const tx = params[0] as { from: string; value?: string };
        const value = BigInt(tx.value ?? 0);
        if (this.balanceOf(tx.from) < value) throw new Error("insufficient funds for transfer");
        return toBeHex(21_000);
      }
      case "eth_sendRawTransaction": return this.mine(params[0] as string);
      case "eth_getTransactionReceipt":
        return this.holdReceipts ? null : this.receipts.get(params[0] as string) ?? null;
      case "eth_getTransactionByHash": return this.txs.get(params[0] as string) ?? null;
      default: throw new Error(`FakeChain: unsupported method ${method}`);
    }
  }

  private mine(raw: string): string {
    const tx = Transaction.from(raw); // recovers sender from the signature
    if (!tx.from || !tx.to || !tx.hash) throw new Error("invalid transaction");
    if (tx.chainId !== this.chainId) throw new Error("invalid chain id");
    const from = getAddress(tx.from);
    const expectedNonce = this.nonces.get(from) ?? 0;
    if (tx.nonce < expectedNonce) throw new Error("nonce too low");
    if (tx.nonce > expectedNonce) throw new Error("nonce too high");
    const maxFee = tx.maxFeePerGas ?? tx.gasPrice ?? 0n;
    const tip = tx.maxPriorityFeePerGas ?? 0n;
    if (maxFee < this.baseFee) throw new Error("max fee per gas less than block base fee");
    if (this.balanceOf(from) < tx.value + tx.gasLimit * maxFee) {
      throw new Error("insufficient funds for gas * price + value");
    }
    const effectiveGasPrice = this.baseFee + (tip < maxFee - this.baseFee ? tip : maxFee - this.baseFee);
    const gasUsed = 21_000n;
    const reverted = this.revertNext;
    this.revertNext = false;

    this.blockNumber += 1;
    this.nonces.set(from, expectedNonce + 1);
    this.balances.set(from, this.balanceOf(from) - gasUsed * effectiveGasPrice - (reverted ? 0n : tx.value));
    if (!reverted) this.fund(tx.to, tx.value);

    const blk = this.block();
    this.txs.set(tx.hash, {
      hash: tx.hash, blockHash: blk.hash, blockNumber: blk.number, transactionIndex: "0x0", type: "0x2",
      from, to: tx.to, nonce: toBeHex(tx.nonce), value: toBeHex(tx.value), gas: toBeHex(tx.gasLimit),
      maxFeePerGas: toBeHex(maxFee), maxPriorityFeePerGas: toBeHex(tip), gasPrice: toBeHex(effectiveGasPrice),
      input: "0x", chainId: toBeHex(this.chainId), accessList: [],
      r: tx.signature!.r, s: tx.signature!.s, yParity: toBeHex(tx.signature!.yParity), v: toBeHex(tx.signature!.yParity),
    });
    this.receipts.set(tx.hash, {
      transactionHash: tx.hash, transactionIndex: "0x0", blockHash: blk.hash, blockNumber: blk.number,
      from, to: tx.to, contractAddress: null, cumulativeGasUsed: toBeHex(gasUsed), gasUsed: toBeHex(gasUsed),
      effectiveGasPrice: toBeHex(effectiveGasPrice), logs: [], logsBloom: "0x" + "00".repeat(256),
      status: reverted ? "0x0" : "0x1", type: "0x2",
    });
    return tx.hash;
  }
}

/** An ethers JsonRpcProvider whose transport is the in-memory FakeChain. */
export class FakeChainProvider extends JsonRpcProvider {
  constructor(public readonly chain: FakeChain) {
    super("http://fake-chain.invalid", undefined, {
      staticNetwork: Network.from(chain.chainId),
      batchMaxCount: 1,
      pollingInterval: 10,
      cacheTimeout: -1,
    });
  }

  override async _send(payload: JsonRpcPayload | JsonRpcPayload[]): Promise<JsonRpcResult[]> {
    const list = Array.isArray(payload) ? payload : [payload];
    return list.map((p) => {
      try {
        return { id: p.id, result: this.chain.handle(p.method, p.params as unknown[]) } as JsonRpcResult;
      } catch (e) {
        return { id: p.id, error: { code: -32000, message: (e as Error).message } } as unknown as JsonRpcResult;
      }
    });
  }
}
