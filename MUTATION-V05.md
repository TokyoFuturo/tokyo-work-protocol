# Mutation check of the v0.5 arbiter contracts (25 Dec 2026)

Method: single-line errors injected one at a time into `reference/src/JuryArbiter.sol` and `reference/src/ChainlinkVrfSource.sol`; for each, the arbiter tests, the source tests and a short invariant run (100 runs, depth 100) were run (`scratchpad/mutate6.py`). A mutant counts as killed when any of those tests fails.

**Result of the full run: 38 mutants, 32 killed, 6 survived.**
After two new source tests (`StubJury` delivery and the id-zero case) the three source-related survivors were re-run on their own (`mutate7.py`) and were killed. The full run was not repeated after that, so the figure for the final code is **35 of 38 killed, 3 survivors left**, assembled from the two runs.

The 3 remaining survivors, each argued to be equivalent (not proven by any tool):
- `if (jr.stake < minStake) jr.inPool = false` removed: the draw re-checks `inPool`, `stake >= minStake` and the unstake delay, so a stale flag cannot seat an under-staked juror.
- `stake >= minStake` changed to `stake > 0` when joining the pool: same re-check at draw time.
- The `Underfunded` check in `ChainlinkVrfSource` removed: the wrapper call then reverts for lack of balance instead, the jury catches it, and the outcome is the same (only the error differs).

Earlier in the day a first run (30 mutants) had 26 killed; its survivors led to the even-count median test and the removal of a dead `AlreadyAppealed` check.

Not covered by this check: the deep invariant run on the final code has been done once (below), not under mutation; the mutation run used the short invariant setting.
