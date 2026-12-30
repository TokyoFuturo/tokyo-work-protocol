# Mutation check R2B (30 Dec 2026): code added in the second v0.7.1 batch

Method as in MUTATION-V07.md: one one-line error per run, whole suite (`forge test --offline --force`, invariant tests included, about 2.5 min per run, via-IR), file restored between mutants (each mutant ran in its own copy).
Batch 1 ran on a copy of the draft taken earlier (mut2/reference); batch 2 on a fresh copy of the current draft (mut3/reference, with AgentSale._send, _reputationFor, JobStats.record edits). The batch 1 mutated lines are identical in both trees.

## Counts
32 mutants: 32 compiled. First pass: 24 killed, 8 survived. After 6 new tests (file test/R2NewGap.t.sol, 7 tests): all 8 survivors killed. 0 equivalent, 0 did not compile.
Full suite on the current draft with the new file: 641 passed, 0 failed, 4 skipped (70 suites).

## Batch 1 (24)
| id | mutant | result |
|---|---|---|
| 1a | _writeReputation value 100/-100 -> 1/-1 | killed |
| 1b | decimals 2 -> 0 | killed |
| 1c | feedbackHash bytes32(0) -> j.deliverable | killed |
| 2a | ERC-1271 staticcall gas() -> fixed 100_000 | killed |
| 2b | returndatasize() < 32 guard removed | SURVIVED -> killed by test_1271_short_answer_is_not_an_admission (a signer returning exactly the 4-byte selector was admitted) |
| 2c | selector comparison removed | killed |
| 3a | _post admitter == arbiter dropped | killed |
| 3b | admitter == sink dropped | killed |
| 3c | admitter == reservedFor dropped | killed |
| 3d | reservedFor == sink dropped | killed |
| 3e | reservedFor _isGroupMember dropped | SURVIVED -> killed by test_reservation_for_a_group_member_of_the_arbiter_is_refused_at_post |
| 4a | reserve: worker == admitter dropped | killed |
| 4b | reserve: worker == sink dropped | killed |
| 4c | reserveFromTender: winner == admitter dropped | SURVIVED -> killed by test_tender_winner_cannot_be_the_admitter_or_the_sink |
| 4d | reserveFromTender: winner == sink dropped | SURVIVED -> killed by the same test |
| 5 | reserveFromTender contentHash clause dropped | killed |
| 6a | adapter: `+ 1` on expiredAt removed | killed |
| 6b | adapter: decided always false | killed |
| 6c | adapter: Completed-when-workerBps>0 removed | killed |
| 6d | adapter: Disputed evaluator = poster | killed |
| 6e | adapter: workerBps() returns 0 | killed |
| 7 | AgentSale.buy second content recheck removed | SURVIVED -> killed by test_a_payout_callback_that_rewrites_the_uri_undoes_the_sale (buyer contract owns the agent token after handover, the payout token's callback rewrites the URI through it) |
| 8a | SplitWorker.claimCredit(token,to) nonReentrant removed | SURVIVED -> killed by test_claimCredit_to_holds_the_lock_during_the_payout |
| 8b | SplitWorker.claimCredit(token) nonReentrant removed | SURVIVED -> killed by test_claimCredit_plain_holds_the_lock_during_the_payout |

8a/8b: not equivalent. Market.withdraw has its own lock, so a re-entered claimCredit is refused either way, but a re-entered `distribute` during a claim is only refused by the team's lock. The tests use a token that calls `distribute` in the middle of the payout and assert it reverts. No funds are lost on the mutant (the allocation just happens early), so this is a guard on ordering, not on value.

## Batch 2 (8, current draft)
| id | mutant | result |
|---|---|---|
| 9a | AgentSale._send: `if (out > amount) out = amount` removed | SURVIVED -> killed by test_a_token_that_takes_more_than_asked_is_clamped_in_the_sale_payout (a token taking twice the amount makes the write-off underflow without the clamp) |
| 9b | _send credits `amount` instead of `amount - out` | killed (R2SalePartial) |
| 9c | _send: out = amount always on a successful token call | killed (R2SalePartial) |
| 10a | _reputationFor: `o != RejectionStood` dropped | killed |
| 10b | _reputationFor: `o != RulingLapse` dropped | killed |
| 11 | JobStats.record: split branch (both outcomes) removed | killed |
| 11a | split branch without RejectionStood | killed |
| 11b | split branch without RulingLapse | killed |

## New tests (test/R2NewGap.t.sol, 4 contracts, 7 tests; each fails on its mutant, passes on the pristine code)
- R2NewGap: short 1271 answer refused; group-member reservation refused at post; tender winner admitter/sink refused.
- R2NewGapSale: payout callback rewriting the URI undoes the sale.
- R2NewGapTeam: both claimCredit overloads hold the lock (two tests).
- R2NewGapSale2: over-taking token is clamped in AgentSale._send (batch 2 tree).
