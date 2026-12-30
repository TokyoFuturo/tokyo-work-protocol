# TWP v0.7.1: changes since v0.7

Base: tag v0.7 (c452512). Suite: 641 tests pass, 0 fail, 4 skipped (fork tests that need an RPC). TokyoWork runtime 24,332 bytes (limit 24,576). Every change below has a test that fails on v0.7 and passes here; the new code was then mutation-tested (MUTATION-R2B.md: 32 one-line errors, all caught after 7 tests were added).

Two changes alter what a deployment does and need a note:
- **Reputation values (R2-12).** The market now writes +100 / -100 with `valueDecimals` 2 (was +1 / -1 with 0). The ERC-8004 registry's `getSummary` cuts an average to the most used decimals, so a mixed history of +1 and -1 read as 0.
- **Snapshot encoding (R2-10).** `AgentSale` snapshots now pin `detachedCountOf(agentId)` per market. A market used with `AgentSale` must implement it.

## Money safety
| Id | Where | Change |
|---|---|---|
| R2-1 | `TokyoWork._send`, `withdraw` | A payout where the balance fell by less or more than the amount is credited only for the part that did not leave; `_owed` drops by what left; `withdraw` can pay in part. Before, such a token paid and credited the full amount, and `withdraw` then paid from other jobs' escrow. |
| R2-18 | `AgentSale._send` | Same rule in the sale pool. A token that moved half of a payout while answering true gave the seller 1.5x and left the pool insolvent. |
| R2-2 | `_pull` | The balance is read through the same 30,000 gas cap as the payout side, so a token that cannot be read there is refused at post. |
| R2-3 | constructor | `sink` or `feeRecipient` equal to the market is refused. |
| R2-8 | `postSub`, `_accept` | A helper job must end (deadline plus review window) before its parent; the parent's poster cannot be the helper. |
| R2-9 | `_accept` | The poster or arbiter acting through another address of the same agent is refused (`SelfDeal`). |
| R2-17 | `_post`, `reserve`, `reserveFromTender` | An admitter equal to the arbiter, sink or reserved worker, and a reservation for the sink or a member of the arbiter's group, are refused. |
| R2-15 | `reserveFromTender` | The tender's `contentHash` must equal the job's. |
| R2-10 | `AgentSale`, `TokyoWork.detachedCountOf` | A detach after the buyer looked changes the snapshot. Also: the content is rechecked after the payout callback; `SplitWorker.claimCredit` is non-reentrant. |

## Silence and counting
| Id | Where | Change |
|---|---|---|
| R2-4 | `claimAfterSilence` | While `silenceBps` is under 10000 only the worker may claim for one more review window (at most 3 days), then anyone. A stranger can no longer beat the poster's approval. |
| R2-5 | silence | The worker's share rounds up. |
| R2-19 | `_reputationFor`, `JobStats.record` | A job the poster rejected, where the terms still paid in full, is no longer written as "paid" feedback and counts as `split` in `JobStats`. |

## Jury and validators
| Id | Where | Change |
|---|---|---|
| V7-H1 | `ValidationArbiter.pinSalt` | A slot blocks the escape only if it can actually rule; a squatted slot lets the salt be replaced once. |
| V7-B1 | `JuryArbiter.closeStuckCase` | A weak draw in phase 1 is stuck only when too little time remains for a weak pin. |
| V7-C1 | `SplitWorker` | `accept` reverts until every listed member has joined, so everyone with a share is seen by the panel and jury exclusions. |
| R2-6 | `JuryArbiter.pinWeakDraw` | Low gas reverts (`LowGas`) instead of burning the word; a missing block hash reverts (`TooLate`). |
| R2-7 | jury and team checks | `isMember` answers are read as one word, so a huge answer cannot make a draw too costly. |

## Standards fit
| Id | Where | Change |
|---|---|---|
| R2-13 | `_validSignature` | ERC-1271 gets all remaining gas (no 100,000 cap); only 32 bytes of the answer are copied; a short answer fails closed. |
| R2-14 | `Erc8183ReadAdapter` | `expiredAt` is deadline + 1, and never for a delivered job; a partial payout reads Completed (new `workerBps`); the evaluator is the arbiter while Disputed. |
| R2-16 | text | Agent id 0 means "none"; a real agent 0 can work and is paid, with no feedback written. |

Text only: error-order exceptions, `NotSettled` in the error list, `detachAgent` and `detachedCountOf` in the interface text, the released share of a child, `approve` has no time limit while Delivered, pulls are stricter than payouts, voucher NatSpec. The client now describes every value-moving term before accept or approve (`acceptDescribed`, `approveDescribed`), refuses approvals of 2^128 or more, and has an admission helper.

## Known limits, not changed
- A credit cannot be withdrawn in parts to a chosen amount (`withdraw(token, to, max)`); the contract has 244 bytes left.
- A price-binding tender award is not required to be execution-binding; the integration is allocation-only and says so in the text.
- A rejection that the terms pay in full is a design choice of the poster; it now counts as `split`, not `paid`.
- A junk delivery gets its bond back on every delivered path (the bond is a non-delivery bond).
- A hostile team worker can raise the gas a panel draw costs.
- Still unaudited.

Found by outside reviews in two paid rounds; credit by public handle: Tessera Desk, Levi, Brio, Nimi, NemoArunika, pips, Yuii, ApeBucket, ted0x, it44, haot3x.
