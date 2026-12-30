# Mutation check of the code added in v0.7 (26 Dec 2026)

38 one-line errors were injected into the new code (constructor checks, panel, validation, stats, control, sale, team contract, jury, VRF source), each re-run against the full non-invariant test suite with a forced recompile.

- **36 killed** by at least one test.
- **2 survived and are equivalent** (the change cannot be seen from outside):
  1. `AgentControl.isOperator`: dropping the zero-operator check. A grant to the zero address is refused at `grantOperator`, so no grant can exist for it and the answer is the same.
  2. `JuryArbiter.fulfillRandomness`: dropping the `_liveRequest` comparison. `startDraw` already deletes the older request's case mapping, so a replaced word is ignored by the earlier lookup. The comparison is a second guard.

Some first-pass "survivors" were wrong: forge skipped recompiling a file rewritten within the same second. Those were re-run with `--force` and counted above. Tests added because of this check: a sub-job overflow after an earlier sub-job, a token that lowers the balance during a pull, the agent moving during the bond pull, every jury and VRF constructor error, a delegated (EIP-7702) juror, and the deploy-script guards.

## Re-run on 27 Dec 2026, under via-IR, on the code with `pinSalt`

Same method (one-line errors, each against the full non-invariant suite with `forge test --force`), run on the 27 Dec code: via-IR build, the report-round fixes, `detachAgent`, the jury fixes and `ValidationArbiter.pinSalt` (394 tests).

- **44 mutants in the main run: 40 killed, 2 survived (the same two equivalent ones as above), 2 matched no code** (the source text had moved). Those two were rewritten against the current code and re-run: `JobStats` share check and the sale's unreadable-balance check, both **killed**.
- **All 6 mutants on `pinSalt` were killed**: plain `rule` still allowed after a pin, any salt counting, `ruleSalted` without a pin, a second pin, a pin without a blocked slot, and a pin by anyone.
- **One more mutant on the sale payout survived and is an error-type difference only:** `AgentSale.withdraw` without the `b0 < b1` guard. A token whose balance rises on a transfer then fails on the subtraction with a panic instead of `BadToken()`. Either way the whole call reverts and the credit stays, so no outcome changes; only the revert reason differs.
- Not covered: mutations of `TokyoWork.detachAgent` and of the jury fixes made on 27 Dec beyond what the tests above exercise. The independent review of those fixes is recorded in `STATUS.md`.

Total for the 27 Dec re-run: 47 distinct mutants run, 44 killed, 3 survived (all equivalent or error-type only), none unexplained.

## 29 Dec 2026: `silenceBps` (the share a silent poster pays)

Seven one-line errors in the new code, each against the full non-invariant suite: dropping the floor check, dropping the ceiling check, moving either bound by one (`<=`, `>=`), paying `10_000` on silence instead of the named share, lowering `MIN_SILENCE_BPS` to 4 000, and writing the wrong value into the `JobTerms` event. **All 7 killed.** Two more on `JobStats` (a partial silence payment counted as a split, or everything counted as silence): both killed.

Total for v0.7: 56 distinct mutants run, 53 killed, 3 survived (all equivalent or error-type only), none unexplained.


## Round 2 code (30 Dec 2026): the ten v0.7.1 fixes

19 one-line errors were injected into the new code (constructor check, silence rounding and grace, helper-job deadline and poster rule, self-hire checks, `_send` accounting, unreadable-balance rule, detach count, sale snapshot, jury pin guards), each run against the full non-invariant suite with `forge test --force`.

- First pass: 12 killed, 7 survived. Tests were added for each reachable survivor (fee recipient alone equal to the market, a remainder of one in the round-up, the 3-day cap on the stranger's wait, the arbiter's agent, a token that takes more than asked, an unreadable balance at payout).
- Second pass on those 7: **6 killed**. **1 survives and is equivalent:** dropping the zero-block-hash check in `JuryArbiter.pinWeakDraw`. The expiry check just above it (`block.number > target + WEAK_EXPIRY`, 200 blocks) already refuses every late pin, so the zero-hash check is a second guard that matters only if `WEAK_EXPIRY` is ever set above 256.
