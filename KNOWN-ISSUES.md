# Known issues in v0.4 (24 Dec 2026)

What we know is still wrong, weak or unproven after the v0.4 fixes. Written for reviewers: start here, then read `NOT-DONE.md`.

No outside human has reviewed this work. The only review so far is the author's tests and four AI reviewers working from briefs. It is not audited.

## Could not be checked against the real contracts

These two findings depend on how the live ERC-8004 and ERC-8217 contracts behave. We tested only against our own mocks.

1. **Pending validation responses (ERC-8004 Validation Registry).** `ValidationArbiter` now waits one hour (`FINALITY_DELAY`) after the validator's last update before a result counts, and refuses to bind a job whose silence payout is below 5 000 bps. Whether a *pending* request reads as a response of 0 with a non-zero `lastUpdate` in the real registry is unverified. If it does, the delay limits the damage but a validator that answers 0 is still final after an hour.
2. **Re-pointing an ERC-8217 binding.** `AgentSale.cancel` no longer lets a stranger cancel a live listing when the controller cannot be read. Whether the real ERC-8217 contract lets a binding be re-pointed or removed at all is unverified, so we do not know how reachable the case is.

## Open by design (documented, not changed)

- **Silent arbiter.** Fixed in the core: a job with an arbiter must have `rulingLapseBps >= 5000`, so a silent arbiter costs the poster at least half. A half-and-half result on silence is still not a ruling.
- **Zero-bond squatter.** Someone can accept an open job with no bond and never deliver, which holds the reward until the deadline. Use a bond or a short deadline.
- **Poster can reject and keep the work at `rejectBps = 0`.** A worker should read `rejectBps` before accepting.
- **Reward cut by a tender (`reserveFromTender`) under a plain `accept`.** A worker who calls `accept` on a job whose reward was cut gets the cut reward. Use `acceptAt` with the expected reward. The fee is not returned on the surplus; the text now says so.
- **Sub-job budget is conservative.** The budget used by a child is not restored when the child is cancelled.
- **Epoch 0.** Before a first sync, `isStale` is false and the epoch history is empty.
- **A to B to A round trip.** An unobserved transfer of the control NFT from A to B and back to A revives A's old operators.
- **The control NFT can be flipped by whoever controls that NFT's contract.** The snapshot shows who controls the agent now; it cannot show that the control contract is honest.
- **Token behaviour.** A token that blocks the market, or changes balances by itself, can leave money stuck although the job status is terminal. "Every status has an exit" is about people, not tokens.
- **Reputation can be faked cheaply.** `MIN_REWARD` (1 000 base units) makes dust jobs cost more; it does not stop one person using several wallets. `JobStats` counts what anyone records and cannot tell two wallets of one person apart.
- **Partial payouts in the ERC-8183 view.** ERC-8183 has no partial payment, so a job where the worker got part of the reward reads as Rejected there. `JobStats` counts it as `split`.
- **Size.** `TokyoWork` is about 23.6 KB of the 24.6 KB limit, which leaves under 1 KB for any further change.
- **ERC-7857 and ERC-8181** are out of scope; the `agent-binding` metadata key is reserved.

## Text still open

- Handover `list` rules and timestamp inequalities are written in prose, not as a table.
- ERC-8004's `feedbackHash` field is reused for the job receipt; the draft says so but ERC-8004 does not define that use.
- The drafts use project-specific names (`TokyoWork`, scope `twp.accept`). An official submission would rename them and move the reference code under `assets/erc-N/`.
- The header `eip`, `created` and `discussions-to` values are placeholders; the linter's four remaining errors are exactly those.

## What changed in v0.4 (all with a test in `reference/test/Fixes24.t.sol` unless noted)

| Id | Fix |
|---|---|
| C1 | A control token that is another token of the same ERC-8004 registry now counts as bound, so the sale moves both tokens. |
| C2, C7 | `SplitWorker` has a fixed market; the bond is paid by the member who accepts, not from the team's balance; the allowance is reset to zero. |
| C3 | `withdraw` judges odd return data by the balance change, as `_send` does. |
| C4 | `AgentSale.buy` rechecks URI and listed metadata after payment and handover; a change reverts. |
| C5 | `isOperator` is false when the controller cannot be read. |
| C6 | `_ownsAgent` uses gas-capped low-level calls and checks the reply length; a malformed reply is "not authorised", not a revert. |
| C8 | `PanelArbiter` refuses votes from members of a team worker (`isMember`). |
| C9, D1 | `ValidationArbiter` waits `FINALITY_DELAY`; `bind` needs `rulingLapseBps >= 5000`. |
| C10 | New `workerBpsOf(id)`; `JobStats` counts partial payouts as `split`; paid volume counts what was actually paid. |
| C11 | `MIN_REWARD` floor on `post`. |
| C12 | The reputation ERC-165 id is reported only when a registry is configured (`supportsInterface` is now `view`). |
| C13 | `AgentControl` and `AgentSale` answer ERC-165. |
| C14 | A stranger cannot cancel a live listing when the controller is unreadable. |
| C17 | EIP-7702 delegated accounts (code `0xef0100…`) may sign admission vouchers with their own key. |
| C19 | `annotate` only points at a commitment that exists. |
| D1 (core) | A job with an arbiter must set `rulingLapseBps >= 5000` (`MIN_LAPSE_BPS`). |
| Interface | `feeBps()`, `feeRecipient()`, `sink()` are in the core interface. |
| Vectors | Snapshot test vector (cast-derived) in the handover text and `test/SnapshotVectors.t.sol`. |
| Text | Three overstated claims rewritten ("no job can remain stuck", "atomic sale", "every state has an exit"); must-reject list completed; fee/tender wording fixed; Security Considerations extended. The core interface id is now `0xa3cc1306`. |

Existing tests changed because of the fixes: `Ids.t.sol` (new core id; no reputation id without a registry), `V02.t.sol` (SplitWorker constructor, member-paid bond, finality delay, annotate preconditions), two fuzz tests (reward floor).
