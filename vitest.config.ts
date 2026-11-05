import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    include: ["test/**/*.test.ts"],
    // Tests never touch a public network; make sure no real RPC URL leaks in.
    env: { SEPOLIA_RPC_URL: "" },
    testTimeout: 20_000,
  },
});
