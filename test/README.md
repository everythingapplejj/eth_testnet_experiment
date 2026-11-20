# IlliniToken Testing Requirements

This file lists the test expectations for the nine IlliniToken Solidity assignments.
Existing suites for Programs 1, 2, 3 and 7 remain unchanged. Programs 4, 5, 6, 8 and 9 now have
module suites, and `contracts/test/AssignmentIntegration.t.sol` tests interoperability with the
existing token, faucet, lending vault and timelock. See `docs/assignment-integration.md` for results.

## Where tests go

This repository has two test suites:

| Location | Language | Runner | Purpose |
|---|---|---|---|
| `contracts/test/*.t.sol` | Solidity | Foundry (`npm run sol:test`) | **IlliniToken assignment tests go here** |
| `test/*.test.ts` | TypeScript | Vitest (`npm test`) | Phase 1 wallet CLI tests (existing) |

`foundry.toml` sets `test = "contracts/test"`, so Foundry only finds Solidity tests in that folder. Use one
test file per assignment, named after the contract, e.g. `contracts/test/TokenFaucet.t.sol`.

```bash
npm run sol:test                                    # all Solidity tests
forge test --match-contract TokenFaucetTest -vvvv   # one assignment, with call traces
```

## Minimum requirements per assignment

Each of the nine programs should eventually include:

- [ ] **At least five automated test cases.**
- [ ] **At least one negative test**: an invalid operation that must revert (`vm.expectRevert`).
- [ ] **Authorization tests** where applicable: calls from the wrong account are rejected (`vm.prank`).
- [ ] **Balance and accounting checks**: token balances, contract balances, and internal records all agree
      after each operation (`assertEq`).
- [ ] **Event checks** where applicable: the right events are emitted with the right arguments
      (`vm.expectEmit`).

Tips:

- Use `makeAddr("alice")`, `makeAddr("bob")`, etc. for named test accounts.
- Use `vm.warp(timestamp)` to test time-dependent logic (Programs 2, 6, 7) without waiting.
- Test edge cases: zero amounts, exact limits (e.g. the full allowance), and repeated calls.

## Progress checklist

| # | Contract | Test file | ≥5 tests | Negative | Authorization | Accounting | Events |
|---|---|---|---|---|---|---|---|
| 1 | `IlliniToken.sol` | `IlliniToken.t.sol` | [ ] | [ ] | [ ] | [ ] | [ ] |
| 2 | `TokenFaucet.sol` | `TokenFaucet.t.sol` | [ ] | [ ] | [ ] | [ ] | [ ] |
| 3 | `TokenVault.sol` | `TokenVault.t.sol` | [ ] | [ ] | [ ] | [ ] | [ ] |
| 4 | `TokenSpender.sol` | `TokenSpender.t.sol` | [x] | [x] | [x] | [x] | [x] |
| 5 | `TokenMarketplace.sol` | `TokenMarketplace.t.sol` | [x] | [x] | [x] | [x] | [x] |
| 6 | `TokenEscrow.sol` | `TokenEscrow.t.sol` | [x] | [x] | [x] | [x] | [x] |
| 7 | `TokenTimelock.sol` | `TokenTimelock.t.sol` | [ ] | [ ] | [ ] | [ ] | [ ] |
| 8 | `MultiSigTreasury.sol` | `MultiSigTreasury.t.sol` | [x] | [x] | [x] | [x] | [x] |
| 9 | `ApprovalSecurityLab.sol` | `ApprovalSecurityLab.t.sol` | [x] | [x] | [x] | [x] | [x] |

As a checklist:

- [ ] Program 1 — IlliniToken tests
- [ ] Program 2 — TokenFaucet tests
- [ ] Program 3 — TokenVault tests
- [x] Program 4 — TokenSpender tests
- [x] Program 5 — TokenMarketplace tests
- [x] Program 6 — TokenEscrow tests
- [ ] Program 7 — TokenTimelock tests
- [x] Program 8 — MultiSigTreasury tests
- [x] Program 9 — ApprovalSecurityLab tests

Suggested test cases for each program are listed in the root `README.md` under
**IlliniToken Solidity Programming Assignments**.

