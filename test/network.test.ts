import { afterEach, describe, expect, it } from "vitest";
import { getConfig } from "../src/config";
import { ConfigError, RpcConnectionError, WrongNetworkError } from "../src/errors";
import { createProvider, getNetworkStatus, redactRpcUrl, verifyNetwork } from "../src/network";
import { FakeChain, FakeChainProvider } from "./helpers/fakeChain";

const providers: { destroy(): void }[] = [];
const fake = (chainId: bigint) => {
  const p = new FakeChainProvider(new FakeChain(chainId));
  providers.push(p);
  return p;
};
afterEach(() => providers.splice(0).forEach((p) => p.destroy()));

describe("chain ID validation", () => {
  it("accepts Sepolia (11155111)", async () => {
    await expect(verifyNetwork(fake(11155111n))).resolves.toBe(11155111n);
  });

  it("rejects Ethereum Mainnet with a specific message", async () => {
    await expect(verifyNetwork(fake(1n))).rejects.toThrow(WrongNetworkError);
    await expect(verifyNetwork(fake(1n))).rejects.toThrow(/Mainnet/);
  });

  it("rejects other unexpected networks (e.g. Holesky, local devnet)", async () => {
    await expect(verifyNetwork(fake(17000n))).rejects.toThrow(/Unexpected network: chain ID 17000/);
    await expect(verifyNetwork(fake(31337n))).rejects.toThrow(WrongNetworkError);
  });

  it("reports network status for Sepolia", async () => {
    const s = await getNetworkStatus(fake(11155111n));
    expect(s.chainId).toBe(11155111n);
    expect(s.blockNumber).toBe(1000);
    expect(s.clientVersion).toBe("FakeChain/1.0");
  });
});

describe("RPC configuration & connection errors", () => {
  it("requires SEPOLIA_RPC_URL", () => {
    expect(() => createProvider(getConfig({}))).toThrow(ConfigError);
    expect(() => createProvider({ rpcUrl: "not a url" })).toThrow(/valid URL/);
    expect(() => createProvider({ rpcUrl: "ftp://x.y" })).toThrow(/http/);
  });

  it("fails fast with a meaningful error when the endpoint is unreachable", async () => {
    const p = createProvider({ rpcUrl: "http://127.0.0.1:9" }); // discard port: nothing listens
    providers.push(p);
    const err = await verifyNetwork(p, { timeoutMs: 5000 }).catch((e) => e);
    expect(err).toBeInstanceOf(RpcConnectionError);
    expect(err.message).toMatch(/connect|timed out/i);
  });

  it("redacts API keys from displayed RPC URLs", () => {
    expect(redactRpcUrl("https://eth-sepolia.g.alchemy.com/v2/SECRETKEY")).toBe("https://eth-sepolia.g.alchemy.com/***");
    expect(redactRpcUrl("https://rpc.example.org")).toBe("https://rpc.example.org");
    expect(redactRpcUrl(undefined)).toBe("(not configured)");
  });

  it("validates numeric env overrides", () => {
    expect(() => getConfig({ TX_CONFIRMATIONS: "0" })).toThrow(ConfigError);
    expect(getConfig({ TX_CONFIRMATIONS: "3" }).confirmations).toBe(3);
  });
});
