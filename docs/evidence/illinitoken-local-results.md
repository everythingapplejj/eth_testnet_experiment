# IlliniToken Local Foundry Results

**16 passed, 0 failed, 0 skipped.** The run covered all nine program groups and the notebook integration demo. Forge ran offline in its local EVM with test fixtures.

- Run time 2026-11-23 18:21:36 to 18:21:41 UTC.
- Source commit `fa6ce7bcb4396d377dcf9bb3a9b4ef5b8ab39ade` from a clean `main` checkout.
- Forge `1.9.0` and Solidity `0.8.30`. Solidity compiled 57 files and reported four function mutability warnings.

## Results for Slides 11–18

Each case starts from its own fixture. Foundry advances the test clock with `vm.warp` for the timing checks. A test passes when the contract reverts where the test expects it to.

| Slide | Program | Passed | Observed result |
| --- | --- | --- | --- |
| 11 | IlliniToken | 2/2 | The deployer received the initial supply of 1,000,000 ILT. The token reported symbol `ILT` and 18 decimals. In the delegated transfer, Bob received 40 ILT and the deployer’s allowance for Alice fell from 100 to 60 ILT. |
| 12 | Token faucet | 2/2 | Alice received 100 ILT per claim. The cooldown read one second remaining at 23:59:59. At 24 hours, the second claim brought her balance to 200 ILT. An immediate repeat in a separate case reverted with `TokenFaucet: cooldown active`. |
| 13 | Lending vault | 2/2 | Withdrawing 400 ILT reduced a 1,000 ILT deposit to 600 ILT. Redeeming the rest cleared the deposit. In the loan case, 500 ILT grew to 540 ILT in 365 simulated days. Full repayment cleared the debt. |
| 14 | Delegated payment | 1/1 | Charlie received 20 ILT. Alice’s balance fell from 1,000 to 980 ILT, and the payment contract’s allowance fell from 50 to 30 ILT. |
| 14 | Marketplace | 1/1 | Buying a book paid the owner 10 ILT and reduced stock from two to one. |
| 15 | Escrow | 2/2 | Delivery confirmation paid the seller 20 ILT. At the deadline in the refund case, release reverted with `TokenEscrow: not releasable`, and the refund restored the buyer’s balance to 1,000 ILT. |
| 16 | Timelock | 2/2 | The beneficiary’s withdrawal reverted with `TokenTimelock: still locked` one second before unlock. At unlock, the beneficiary received 100 ILT and the lock recorded the withdrawal. |
| 16 | Multisig treasury | 2/2 | Execution reverted with `MultiSigTreasury: not executable` when only one owner approved. Two distinct owners approved in the successful case, and execution paid Wallet D (Dana) 20 ILT. |
| 17 | Approval cap | 1/1 | A request above the approved amount reverted. The passing assertions verified a 50 ILT allowance and a 1,000 ILT owner balance afterward. |
| 18 | Notebook demo | 1/1 | A faucet claim funded a marketplace purchase through a separate ERC-20 approval. The balance and stock changes are below. |

### Notebook Purchase

The faucet transferred 100 ILT to Wallet D. Wallet D approved the marketplace to spend 40 ILT, and the purchase transferred 40 ILT to the owner for one Lab notebook.

| State | After approval | After purchase |
| --- | ---: | ---: |
| Wallet D balance | 100 ILT | 60 ILT |
| Marketplace allowance | 40 ILT | 0 ILT |
| Lab notebooks in stock | 2 | 1 |

The final `totalSupply()` read returned 1,000,000 ILT.

```text
[PASS] test_FaucetTokensCanFundMarketplacePurchase() (gas: 482803)
```

## Passing Foundry Cases

| Log | Suite | Tests reported as `[PASS]` |
| --- | --- | --- |
| `01-token.log` | [`IlliniTokenTest`](../../contracts/test/IlliniToken.t.sol) | `test_InitialSupplyAndMetadata`<br>`test_TransferFromConsumesFiniteAllowance` |
| `02-faucet.log` | [`TokenFaucetTest`](../../contracts/test/TokenFaucet.t.sol) | `test_RequestSucceedsExactlyAfterCooldown`<br>`test_RevertDuringCooldownEvenAtTimestampZero` |
| `03-vault.log` | [`TokenVaultTest`](../../contracts/test/TokenVault.t.sol) | `test_DepositWithdrawAndRedeem`<br>`test_FullRepaymentClearsDebtAndStopsInterest` |
| `04-spender.log` | [`TokenSpenderTest`](../../contracts/test/TokenSpender.t.sol) | `testPayment` |
| `05-marketplace.log` | [`TokenMarketplaceTest`](../../contracts/test/TokenMarketplace.t.sol) | `testPurchase` |
| `06-escrow.log` | [`TokenEscrowTest`](../../contracts/test/TokenEscrow.t.sol) | `testDeadlineRefund`<br>`testRelease` |
| `07-timelock.log` | [`TokenTimelockTest`](../../contracts/test/TokenTimelock.t.sol) | `test_BeneficiaryCanWithdrawAtUnlockTime`<br>`test_RevertBeforeUnlockTime` |
| `08-treasury.log` | [`MultiSigTreasuryTest`](../../contracts/test/MultiSigTreasury.t.sol) | `testOneApproval`<br>`testTwoApprovals` |
| `09-approval-cap.log` | [`ApprovalSecurityLabTest`](../../contracts/test/ApprovalSecurityLab.t.sol) | `testAboveAllowance` |
| `10-notebook.log` | [`AssignmentIntegrationTest`](../../contracts/test/AssignmentIntegration.t.sol) | `test_FaucetTokensCanFundMarketplacePurchase` |

## Reproducing the Notebook Case

From the repository root with Forge and the cached Solidity compiler, run the exact notebook case.

```sh
forge test --offline --match-contract '^AssignmentIntegrationTest$' \
  --match-test '^test_FaucetTokensCanFundMarketplacePurchase(\(\))?$' -vvvv
```

The full runner saved `report.json` and the ten suite logs locally under `Downloads/IlliniToken Test Runs/20261123-122136-q93av0nk/`.
