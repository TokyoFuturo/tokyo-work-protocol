# Mutation check of the v0.7.3 changes (1 Jan 2027)

Each change was broken on purpose in a scratch copy (real build settings: via-IR, optimizer runs 1) and the suites `V073`, `V072` and `Killers` were run. Every mutant made at least one test fail.

| # | Mutant | Result |
|---|---|---|
| 1 | silence writes a "paid" mark again | killed (6) |
| 2 | a team may list the parent's poster | killed (2) |
| 3 | role-group check removed at `accept` | killed (4) |
| 4 | role-group check removed at `reserve` | killed (2) |
| 5 | a parked mark not counted as open | killed (16) |
| 6 | `retryFeedback` never releases the count | killed (2) |
| 7 | the latch is never consulted | killed (2) |
| 8 | the latch is never set | killed (2) |
| 9 | the `agentWallet` key accepted | killed (2) |
| 10 | adapter rounds the silence share down | killed (6) |

Not mutated: the assembly helpers (`_isGroupMember`, `_isWord`, `_balAt`), which the existing suites cover end to end (every team, group, admission and balance test goes through them), and the client, whose new checks each have a test. The deep invariant suite (`DeepInvariant`, 100 runs of 10,000 calls, two token types) passes with the parked-mark rule in the open-job invariant.
