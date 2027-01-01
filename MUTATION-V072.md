# Mutation check of the v0.7.2 gap-closing code (1 Jan 2027)

Method: 23 one-line errors injected by a script into a scratch copy of `reference/` (never into this tree), each run against the full non-invariant suite (`forge test --no-match-contract DeepInvariant`, optimizer runs 1, via-IR, 678 to 681 tests depending on the run). A mutant counts as killed when at least one test fails. The script is not kept in the repository (it was a 40-line throwaway); the mutants are listed below in enough detail to repeat by hand. This is a reduced run: only the code added in the gap-closing pass was mutated (nothing from v0.7 or v0.7.1, whose notes are in `MUTATION-V07.md` and `MUTATION-R2B.md`).

**Result: 23 of 23 killed in the end. 2 mutants survived the first run and led to 2 new tests; 2 mutants were invalid (did not compile) and were rewritten.**

| # | Area | Mutant | Result |
|---|---|---|---|
| 0 | 6(b) | drop the poster member check at accept | killed (`test_6b_..poster_or_the_sink..`) |
| 1 | 6(b) | drop the arbiter member check | killed (`test_6b_..arbiter..`) |
| 2 | 6(b) | drop the admitter member check | killed (`test_6b_..admitter..`) |
| 3 | 6(b) | drop the sink member check | killed (first version did not compile, rewritten) |
| 4 | 6(b) | drop the sentinel exemption | killed by the older `Fixes27` test `test_a_worker_that_claims_every_voter_cannot_disable_the_panel` |
| 5 | 4 | `retryFeedback` does not clear the flag before the call | killed (written twice) |
| 6 | 4 | `retryFeedback` does not restore the flag when the call fails again | killed (first version did not compile, rewritten) |
| 7 | 4 | a failed unpaid write stored as paid | killed (the -100 retry test) |
| 8 | 4 | retry writes the opposite sign | killed |
| 9 | 4 | gas reserve after the call 50 000 to 0 | **survived the first run**; killed by the new gas-limit sweep test `test_4_with_a_registry_that_burns_its_gas_every_gas_limit_...` |
| 10 | 6(f) | fee not counted in the sub-job budget | killed (`test_sub_job_rules` and `test_6f_*`) |
| 11 | 7 | drop the `units == 1` check | killed |
| 12 | 7 | reveal check off by one (`>=`) | killed |
| 13 | 7 | drop the reveal check | killed |
| 14 | 7 | `_conflicted` forgets the sink | killed (`test_admitter_and_reservation_conflicts_refused`) |
| 15 | 13(a) | a record naming any other address accepted as the singleton | **survived the first run** (the singleton's "unknown" answer and the inconsistency rule gave the same outcome in the existing tests); killed by the new `test_13a_a_record_naming_another_contract_is_unsupported_even_if_the_singleton_also_answers` |
| 16 | 13(a) | drop the "record names the singleton but the singleton says unknown" refusal | killed |
| 17 | 13(a) | an unreadable record ignored | killed |
| 18 | 13(b) | `UnknownAgent` accepted for any agent id | killed |
| 19 | 13(c) | restore the bound-to-self shortcut in `AgentSale._bindingHash` | killed |
| 20 | 13(d) | drop the `_bindingHash` call in `list` | killed |
| 21 | 13(d) | a failed hash read returns zero instead of reverting | killed |
| 22 | 13(d) | drop the agent-id comparison in the hash read | killed |

Not mutated: `AgentControl._record`'s length and ABI-offset checks (`off != 0x20`, `len == 20`, `n >= 96`), the `feedbackDue` public getter, the `_accept` ordering relative to the other `SelfDeal` checks, and all of the documents. The mutants were run on the optimizer-runs-1 build that is the shipped setting; a run under other settings was tried once (optimizer off) and abandoned because it made 6 gas-bound tests fail for reasons unrelated to the mutants.
