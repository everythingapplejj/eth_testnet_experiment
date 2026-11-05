import { JsonRpcProvider, Network, isError, type Provider } from "ethers";
import { FORBIDDEN_CHAINS, SEPOLIA, type AppConfig } from "./config";
import { ConfigError, RpcConnectionError, WrongNetworkError } from "./errors";

/**
 * Create a provider for the configured Sepolia RPC URL.
 *
 * `staticNetwork` stops ethers from silently retrying network detection forever when
 * the endpoint is down; instead we verify the chain ID ourselves (see verifyNetwork)
 * and fail fast with a clear error.
 */
export function createProvider(config: Pick<AppConfig, "rpcUrl">): JsonRpcProvider {
  if (!config.rpcUrl) {
    throw new ConfigError(
      "SEPOLIA_RPC_URL is not set.",
      "Copy .env.example to .env and set SEPOLIA_RPC_URL to a Sepolia JSON-RPC endpoint.",
    );
  }
  let url: URL;
  try {
    url = new URL(config.rpcUrl);
  } catch {
    throw new ConfigError("SEPOLIA_RPC_URL is not a valid URL.");
  }
  if (!["http:", "https:"].includes(url.protocol)) {
    throw new ConfigError(`SEPOLIA_RPC_URL must use http(s), got "${url.protocol}".`);
  }
  return new JsonRpcProvider(config.rpcUrl, undefined, {
    staticNetwork: Network.from(SEPOLIA.chainId),
    batchMaxCount: 1,
  });
}

/** Show an RPC URL without leaking API keys embedded in the path, query or credentials. */
export function redactRpcUrl(rpcUrl: string | undefined): string {
  if (!rpcUrl) return "(not configured)";
  try {
    const u = new URL(rpcUrl);
    const hasSecretBits = u.pathname.length > 1 || u.search || u.username || u.password;
    return `${u.protocol}//${u.host}${hasSecretBits ? "/***" : ""}`;
  } catch {
    return "(invalid URL)";
  }
}

async function withTimeout<T>(p: Promise<T>, ms: number, what: string): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new RpcConnectionError(`${what} timed out after ${ms} ms.`,
      "Check that SEPOLIA_RPC_URL is reachable, or raise RPC_TIMEOUT_MS.")), ms);
  });
  try {
    return await Promise.race([p, timeout]);
  } finally {
    clearTimeout(timer);
  }
}

function connectionError(err: unknown): RpcConnectionError {
  const raw = err instanceof Error ? err.message : String(err);
  const text = `${raw} ${(err as { cause?: { code?: string } })?.cause?.code ?? ""}`;
  if (/401|403|unauthori[sz]ed|forbidden|invalid api key|must be authenticated/i.test(text)) {
    return new RpcConnectionError("The RPC endpoint rejected the request (authentication failed).",
      "Check the API key / project ID in SEPOLIA_RPC_URL.");
  }
  if (/429|rate limit|too many requests/i.test(text)) {
    return new RpcConnectionError("The RPC endpoint is rate-limiting requests.",
      "Wait a moment, or use a different / dedicated Sepolia RPC endpoint.");
  }
  if (/ENOTFOUND|EAI_AGAIN|getaddrinfo/i.test(text)) {
    return new RpcConnectionError("Could not resolve the RPC host (DNS failure).",
      "Check the hostname in SEPOLIA_RPC_URL and your internet connection.");
  }
  if (/ECONNREFUSED|ECONNRESET|fetch failed|socket hang up/i.test(text) || isError(err, "NETWORK_ERROR")) {
    return new RpcConnectionError("Could not connect to the RPC endpoint.",
      "Check SEPOLIA_RPC_URL and your internet connection.");
  }
  if (err instanceof RpcConnectionError) return err;
  const short = (err as { shortMessage?: string })?.shortMessage ?? raw;
  return new RpcConnectionError(`RPC request failed: ${short}`, "Run `npm run network:status` to diagnose.");
}

/**
 * Ask the node for its chain ID (bypassing any cached/static network) and refuse to
 * continue unless it is Sepolia. Every command that touches the chain calls this first.
 */
export async function verifyNetwork(
  provider: Provider & { send?: JsonRpcProvider["send"] },
  opts: { timeoutMs?: number; expectedChainId?: bigint } = {},
): Promise<bigint> {
  const expected = opts.expectedChainId ?? SEPOLIA.chainId;
  let chainId: bigint;
  try {
    const raw = provider.send
      ? await withTimeout(provider.send("eth_chainId", []), opts.timeoutMs ?? 15_000, "eth_chainId")
      : (await provider.getNetwork()).chainId;
    chainId = BigInt(raw);
  } catch (err) {
    throw connectionError(err);
  }

  const forbidden = FORBIDDEN_CHAINS[chainId.toString()];
  if (forbidden) {
    throw new WrongNetworkError(
      `Refusing to run: the RPC endpoint is connected to ${forbidden} (chain ID ${chainId}).`,
      "This tool only operates on Ethereum Sepolia (chain ID 11155111). Fix SEPOLIA_RPC_URL.",
    );
  }
  if (chainId !== expected) {
    throw new WrongNetworkError(
      `Unexpected network: chain ID ${chainId}, expected ${expected} (${SEPOLIA.displayName}).`,
      "Point SEPOLIA_RPC_URL at a Sepolia endpoint.",
    );
  }
  return chainId;
}

export interface NetworkStatus {
  chainId: bigint;
  networkName: string;
  blockNumber: number;
  gasPriceWei: bigint | null;
  clientVersion: string | null;
}

export async function getNetworkStatus(provider: JsonRpcProvider, timeoutMs = 15_000): Promise<NetworkStatus> {
  const chainId = await verifyNetwork(provider, { timeoutMs });
  try {
    const [blockNumber, feeData, clientVersion] = await withTimeout(
      Promise.all([
        provider.getBlockNumber(),
        provider.getFeeData().catch(() => null),
        provider.send("web3_clientVersion", []).catch(() => null) as Promise<string | null>,
      ]),
      timeoutMs,
      "Network status query",
    );
    return {
      chainId,
      networkName: SEPOLIA.displayName,
      blockNumber,
      gasPriceWei: feeData?.gasPrice ?? null,
      clientVersion,
    };
  } catch (err) {
    throw connectionError(err);
  }
}
