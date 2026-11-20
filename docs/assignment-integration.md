# Remaining IlliniToken Assignments: Integration Notes

## Scope and baseline

This contribution starts from shared `main` commit `ed70ac2640a73325c9d34d26a17d940c12da312c`. The README defines nine programs but does not assign individual team members to them. Programs 4, 5, 6, 8 and 9 were comment-only placeholders; this contribution implements those five in place.

The existing `IlliniToken.sol`, `TokenFaucet.sol`, `TokenVault.sol`, `TokenTimelock.sol`, `TestToken.sol`, their tests, wallet CLI, package files, compiler configuration and dependency submodule revisions are preserved. There is no duplicate project directory, replacement token, new dependency, or alternate build system. These changes are prepared on a feature branch for review, not written to `main`.

## Integration conventions

New contracts use Solidity `^0.8.24`, accept a deployed token address, expose `illiniToken`, and import `IERC20`, `SafeERC20`, and `ReentrancyGuard` through the existing remappings. Each constructor rejects the zero address and an address without contract code. Tests use the repository's actual `IlliniToken`, `forge-std/Test.sol`, and named Alice/Bob/Charlie/Dana test accounts. All token amounts are integer base units: `1 ether` in Solidity means 1 ILT with 18 decimals here, not an ETH payment.

| Contract | Constructor | Public assignment functions |
|---|---|---|
| TokenSpender | `(address tokenAddress, address recipient)` | `spendTokens(from, amount)`, `checkAllowance(user)`, `checkBalance(user)` |
| TokenMarketplace | `(address tokenAddress)` | `addProduct(name, price, stock)`, `updateProductPrice(id, price)`, `buyProduct(id)`, `getProduct(id)` |
| TokenEscrow | `(address tokenAddress)` | `createEscrow(seller, amount, deadline)`, `confirmDelivery(id)`, `requestRefund(id)`, `getEscrowStatus(id)` |
| MultiSigTreasury | `(address tokenAddress, address[3] owners)` | `proposeTransfer(to, amount)`, `approveTransfer(id)`, `executeTransfer(id)`, `getApprovalCount(id)` |
| ApprovalSecurityLab | `(address tokenAddress)` | `executeApprovedTransfer(from, to, amount)`, `checkAllowance(owner)` |

The token address may be the existing deployment when these contracts are eventually deployed to Sepolia. No redeployment or modification of the shared token is needed. There was no Sepolia deployment during this work.

Use named imports when combining existing modules: `TokenTimelock.sol` declares its own `IlliniToken` interface, while `IlliniToken.sol` defines the actual token contract. The integration tests import only `TokenTimelock` from its file, avoiding a duplicate symbol without changing either existing file.

## Business rules and accounting

**Program 4 — TokenSpender.** Only the payer (`msg.sender == from`) can trigger payment; tokens go to the immutable constructor recipient. The allowance belongs to this spender contract, not the transaction caller. `totalPaid` records successful payments and `Payment` records payer, recipient and amount. Failed transfers roll back records and preserve allowances. This explicitly narrows the caller authority compared with the intentionally unrestricted lab.

**Program 5 — TokenMarketplace.** The deployer is the permanent marketplace owner and payment recipient. Only that owner can create named products and update nonzero prices. Product IDs start at zero, and each purchase consumes one stock unit. Repeat purchases are allowed while stock remains. Failed payments roll back stock. `ProductAdded`, `PriceUpdated` and `Purchased` expose lifecycle changes; a purchase models a virtual entitlement, not verified physical delivery.

**Program 6 — TokenEscrow.** A buyer approves the escrow and creates a funded record with a distinct nonzero seller, positive amount and future deadline. The buyer alone can confirm delivery strictly before the deadline, or claim a refund at or after it. Sellers and strangers cannot settle. A record is settled at most once. The states are `Funded = 0`, `Released = 1`, `Refunded = 2`; failed transfers roll back settlement. Funding checks the actual received balance, matching the existing custody contracts' rejection of fee-on-transfer behavior. `Created` and `Settled` expose the transitions. This deadline rule is a classroom policy, not dispute arbitration.

**Program 8 — MultiSigTreasury.** Exactly three distinct nonzero owners are fixed at deployment. Proposing a transfer does not count as approval. Two distinct explicit approvals are required; only an owner may propose, approve or execute. Execution is single-use, and a failed underfunded execution can be retried after funding. The treasury is funded with normal ILT transfers. Proposal IDs, approval flags and execution state are queryable; proposal, approval and execution events are emitted.

**Program 9 — ApprovalSecurityLab.** The lab deliberately permits any caller to use an allowance granted to it and choose the recipient. Its `Observation` event reports the amount, allowance before/after, and both account balances before/after. Only use this contract with disposable tokens and developer-controlled accounts. Failed attempts revert, so their events cannot persist; their outcomes are recorded by negative test assertions instead.

## Compatibility with existing programs

The original vault is a share-based lending vault, not a simple fixed deposit ledger. Integration tests use its existing `deposit`, `withdraw`, `redeem`, `shares`, `depositBalance`, collateral, borrowing and repayment functions without replacing those semantics. The original timelock uses `createLock`, `getLock` and `withdraw`; those names are preserved even though the older assignment text suggests different names.

Five integration scenarios verify:

1. Faucet-issued ILT pays for a marketplace purchase and consumes the purchase allowance.
2. A vault withdrawal funds escrow; the seller then uses the existing timelock to release tokens to Dana.
3. A 2-of-3 treasury payment can be deposited into and redeemed from the existing vault.
4. Delegated payment coexists with collateralized borrowing and repayment without changing debt or unrelated allowances.
5. A lab allowance exposes Alice's wallet tokens but does not let the lab spend unapproved vault/escrow custody; revocation protects tokens subsequently withdrawn to Alice.

## Observed approval behavior

Each row is an independent test using Alice's initial 1,000 ILT. Whole-token amounts are shown below. These observations use the existing custom `IlliniToken`, which itself preserves the maximum allowance; they are not inferred from a replacement OpenZeppelin token.

| Experiment | Result |
|---|---|
| Exact 50 ILT delegation to Bob | Alice 1,000 → 950; Bob 1,000 → 1,050; allowance 50 → 0. |
| Charlie redirects 50 from Alice to Dana | Succeeds using Alice's prior approval; Dana receives 50 without Alice initiating that transfer. |
| Spend 51 with allowance 50 | Reverts; Alice's balance and allowance remain unchanged. |
| Revoke with `approve(lab, 0)` | Later spending reverts. Revocation cannot undo previous transfers. |
| Limited allowance 50 | A 50-token transfer succeeds, then an extra base-unit transfer fails. |
| Unlimited allowance | The lab spends 1,000, then another 10 after Alice receives more; maximum allowance remains unchanged. |
| Attempt to spend 1,001 from balance 1,000 | Reverts; finite allowance also rolls back even though the existing token updates it before its balance check. |
| Event for 20-token transfer | Allowance 50 → 30; Alice 1,000 → 980; Dana 0 → 20, matching event fields. |

Approval authorizes the spender contract, not a business purpose or intended recipient. Restricting caller and recipient in the normal spender reduces that authority. Limited allowances cap exposure; they do not make a malicious spender safe.

## Validation and reproduction

Measured with Solidity 0.8.30 and Foundry 1.4.4, using the repository's unchanged `foundry.toml`, original dependency revisions and npm lockfile:

- Before changes: **53 Solidity tests passed**.
- After changes: **116 Solidity tests passed**, zero failures/skips: all 53 existing tests plus 58 new module tests and 5 integration tests.
- Existing TypeScript CLI: **57 tests passed** across four files.
- TypeScript typecheck: passed.
- Existing vault fuzz tests remain enabled with their original 256-run behavior.

New module counts: TokenSpender 10, TokenMarketplace 11, TokenEscrow 14, MultiSigTreasury 13, ApprovalSecurityLab 10. All include negative paths, accounting, applicable caller permissions and event assertions.

From the repository root:

```sh
git submodule update --init --recursive
npm ci
npm run sol:build
npm run sol:test
npm test
npm run typecheck
forge test --match-contract AssignmentIntegrationTest -vv
forge test --gas-report
```

Actual baseline, Solidity, TypeScript, typecheck and gas outputs are stored in `docs/evidence/remaining-assignments/`. The execution environment used a locally installed Foundry binary and a verified Solidity 0.8.30 executable via `--use`; no changes to the repository's scripts were needed. A global signature-cache permission warning in the retained output does not change test results.

Gas figures are local Foundry measurements, not Sepolia receipt fees or fiat costs. No public-chain transactions, wallet credentials or private keys are part of this contribution. The lab is intentionally unsafe, and passing tests are regression evidence rather than an independent security audit.
