import { formatEther, formatUnits } from "ethers";

/** Fixed-decimal ETH string without floating-point rounding (truncates). */
export function formatEth(wei: bigint, decimals = 6): string {
  const negative = wei < 0n;
  const [whole, frac = ""] = formatEther(negative ? -wei : wei).split(".");
  const fixed = decimals > 0 ? `${whole}.${frac.padEnd(decimals, "0").slice(0, decimals)}` : whole!;
  return `${negative ? "-" : ""}${fixed}`;
}

/** Gwei with full precision, trailing zeros trimmed (Sepolia fees are often < 0.001 gwei). */
export function formatGwei(wei: bigint): string {
  const s = formatUnits(wei, "gwei").replace(/(\.\d*?)0+$/, "$1").replace(/\.$/, "");
  return `${s} gwei`;
}
