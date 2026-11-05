/** The four fixed research identities. Order matters: A is the funding wallet. */
export const WALLET_DEFINITIONS = [
  { id: "A", name: "Alice", role: "Primary test wallet" },
  { id: "B", name: "Bob", role: "Secondary test wallet" },
  { id: "C", name: "Charlie", role: "Security experiment wallet" },
  { id: "D", name: "Dana", role: "Receiving/observation wallet" },
] as const;

export type WalletId = (typeof WALLET_DEFINITIONS)[number]["id"];
export const FUNDING_WALLET_ID: WalletId = "A";
