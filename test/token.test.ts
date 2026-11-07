import { Interface, formatUnits } from "ethers";
import { afterEach, describe, expect, it } from "vitest";
import { getTokenReport, resolveTokenAddress } from "../src/token";
import { FakeChain, FakeChainProvider } from "./helpers/fakeChain";

const address = "0x1111111111111111111111111111111111111111";
const alice = { id: "A" as const, name: "Alice", role: "Primary test wallet", address: "0x2222222222222222222222222222222222222222" };
const bob = { id: "B" as const, name: "Bob", role: "Secondary test wallet", address: "0x3333333333333333333333333333333333333333" };
const abi = new Interface([
  "function name() view returns (string)", "function symbol() view returns (string)",
  "function decimals() view returns (uint8)", "function owner() view returns (address)",
  "function totalSupply() view returns (uint256)", "function balanceOf(address) view returns (uint256)",
]);
const supply = 1_000_000n * 10n ** 18n;
const bobBalance = 1234567890123456789n;

class TokenChain extends FakeChain {
  code = "0x6000";
  blockTags: unknown[] = [];

  override handle(method: string, params: unknown[]): unknown {
    if (method === "eth_getCode") {
      this.blockTags.push(params[1]);
      return this.code;
    }
    if (method === "eth_call") {
      this.blockTags.push(params[1]);
      const call = abi.parseTransaction(params[0] as { data: string });
      if (!call) throw new Error("Unknown contract call");
      const values: Record<string, unknown> = {
        name: "IlliniToken", symbol: "ILT", decimals: 18, owner: alice.address, totalSupply: supply,
      };
      const value = call.name === "balanceOf"
        ? (call.args[0] === bob.address ? bobBalance : supply - bobBalance)
        : values[call.name];
      return abi.encodeFunctionResult(call.fragment, [value]);
    }
    return super.handle(method, params);
  }
}

const providers: FakeChainProvider[] = [];
afterEach(() => providers.splice(0).forEach(p => p.destroy()));

function setup() {
  const chain = new TokenChain();
  const provider = new FakeChainProvider(chain);
  providers.push(provider);
  return { chain, provider };
}

describe("IlliniToken status", () => {
  it("rejects missing, placeholder, transaction-hash and zero addresses with useful guidance", () => {
    expect(() => resolveTokenAddress(undefined)).toThrow(/not configured/);
    for (const value of ["YOUR_CONTRACT_ADDRESS", `0x${"a".repeat(64)}`, `0x${"0".repeat(40)}`]) {
      expect(() => resolveTokenAddress(value)).toThrow();
    }
    expect(resolveTokenAddress(` ${address} `)).toBe(address);
  });

  it("reports an address with no deployed code instead of attempting token reads", async () => {
    const { chain, provider } = setup();
    chain.code = "0x";
    await expect(getTokenReport(provider, address, [alice])).rejects.toThrow(/No contract is deployed/);
    expect(chain.blockTags).toHaveLength(1);
  });

  it("decodes token metadata and exact balances from RPC at one consistent block", async () => {
    const { chain, provider } = setup();
    const report = await getTokenReport(provider, address, [alice, bob]);
    expect(report).toMatchObject({ name: "IlliniToken", symbol: "ILT", decimals: 18, owner: alice.address, totalSupply: supply });
    expect(report.wallets.map(w => w.balance)).toEqual([supply - bobBalance, bobBalance]);
    expect(formatUnits(report.wallets[1]!.balance, report.decimals)).toBe("1.234567890123456789");
    expect(chain.blockTags).toHaveLength(8);
    expect(chain.blockTags.every(tag => tag === "0x3e8")).toBe(true);
    expect(chain.calls.some(method => method.startsWith("eth_send"))).toBe(false);
  });
});
