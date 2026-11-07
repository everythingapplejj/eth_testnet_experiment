import { Contract, ZeroAddress, getAddress, type Provider } from "ethers";
import { ConfigError, ValidationError } from "./errors";
import type { PublicWallet } from "./wallets/keystore";

const TOKEN_ABI = [
  "function name() view returns (string)",
  "function symbol() view returns (string)",
  "function decimals() view returns (uint8)",
  "function owner() view returns (address)",
  "function totalSupply() view returns (uint256)",
  "function balanceOf(address) view returns (uint256)",
];

export function resolveTokenAddress(value: string | undefined): string {
  const hint = "Set ILT_ADDRESS in .env to the address printed under 'Deployed to:', or pass --address <contract-address>.";
  if (!value?.trim()) throw new ConfigError("IlliniToken contract address is not configured.", hint);
  let address: string;
  try {
    address = getAddress(value.trim());
  } catch {
    throw new ConfigError("Invalid IlliniToken contract address (expected 0x followed by 40 hex characters).", hint);
  }
  if (address === ZeroAddress) throw new ConfigError("IlliniToken contract address cannot be the zero address.", hint);
  return address;
}

/** Read-only token snapshot. Caller must verify the network first. */
export async function getTokenReport(provider: Provider, value: string, wallets: PublicWallet[]) {
  const address = resolveTokenAddress(value);
  const blockNumber = await provider.getBlockNumber();
  if (await provider.getCode(address, blockNumber) === "0x") {
    throw new ValidationError("No contract is deployed at this address on Sepolia.",
      "Check the deployment receipt and use its contract address, rather than a wallet address or transaction hash.");
  }
  const token = new Contract(address, TOKEN_ABI, provider);
  const overrides = { blockTag: blockNumber };
  const [name, symbol, decimals, owner, totalSupply, balances] = await Promise.all([
    token.getFunction("name")(overrides),
    token.getFunction("symbol")(overrides),
    token.getFunction("decimals")(overrides),
    token.getFunction("owner")(overrides),
    token.getFunction("totalSupply")(overrides),
    Promise.all(wallets.map(async (w) => ({
      id: w.id, name: w.name, role: w.role, address: w.address,
      balance: BigInt(await token.getFunction("balanceOf")(w.address, overrides)),
    }))),
  ]);
  return {
    address, blockNumber, name: String(name), symbol: String(symbol),
    decimals: Number(decimals), owner: String(owner), totalSupply: BigInt(totalSupply), wallets: balances,
  };
}
