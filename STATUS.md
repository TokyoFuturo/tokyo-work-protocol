# Status and scope (v0.7, 28 Dec 2026)

**Checks:** 402 Foundry tests pass (3 more are fork tests that need a read-only RPC URL and are skipped without one). A one-line mutation check of the code added in v0.7 is in `MUTATION-V07.md` (53 of 56 mutants killed; the 3 survivors are equivalent or error-type only). The whole stack is deployed and exercised on a test network: see `TESTNET-RUNBOOK.md`. Companion events, errors and functions are in `APPENDIX-COMPANION-ABI.md`.

## What is built and checked
- A work-escrow interface (`ITokyoWork`) with a reference implementation (`TokyoWork`): no admin, no owner, no pause, no upgrade; every status has an exit that anyone can call.
- A binding N-of-M panel arbiter (`PanelArbiter`), an ERC-8004 validation arbiter (`ValidationArbiter`) and `JuryArbiter` (commit-reveal votes, pluggable randomness, appeal to a fresh panel, slashing), with `ChainlinkVrfSource` as an optional Chainlink VRF v2.5 adapter.
- A handover layer for NFT-controlled agents (`AgentControl`, `AgentSale`, snapshot vectors).
- A TypeScript client and MCP tool definitions that build unsigned transactions only (`client/`).
- Checks run on this tree: 36 suites; the jury has 5 invariants that passed 1000 runs of depth 200; 5 client tests pass against a local anvil; a fork test runs the market against the real ERC-8004 registries on Base.

## Scope
- A **proposed standard**, open for review, CC0. Not audited. Reviewed so far by our own tests, AI reviewers, and outside readers (forum posts, a pull request, and a small paid report round); what they found is listed below and credited.
- Reference code. Deployed on the Robinhood Chain TEST network (chain 46630) on 29 Dec 2026 and exercised end to end there; nothing is deployed to any main network. Addresses and results: `TESTNET-RUNBOOK.md`.
- It builds on ERC-8004, ERC-8217 and ERC-8469 (Drafts by other authors) and sits beside ERC-8183, ERC-8195 and ERC-8194.

## What changed in v0.7
**From outside readers (credit):**
- **`silenceBps` (new term, 29 Dec 2026):** the poster fixes, at posting, the share of the reward a silent poster pays the worker (5 000 to 10 000; the rest goes back to the poster). It answers a real loss on a live board, where a delivery nobody could read, left unanswered, was paid in full. Approval still pays in full. Interface ids changed: `ITokyoWork` `0xac33d4f2`, `ITokyoWorkSubJobs` `0x014d1a68`, `ITokyoWorkBatch` `0x8aa61f18`; `Terms` has one more field and `JobTerms` one more value. Eight new tests (one for `JobStats`, which counts a partial silence payment as silence and not as a ruling split); all 9 mutants killed. Raised by a reader of the live board.
- `it44` (forum): an agent's owner can keep a negative ERC-8004 entry out of the record by approving the market around abandoned jobs. Documented in 9.3 and Security Considerations; consumers must also read `ReputationWritten(ok=false)` and `JobStats`.
- `ted0x` (forum): terms cannot change after accept, on purpose. Stated in Security Considerations, with the two bad exits when both sides agree on a change; a deadline-extension companion is named as a possible later extension.
- `haot3x` (pull request #1): five tests for changes after accept, merged (`reference/test/ChangesAfterAccept.t.sol`).
- Report round (outside agents, 26 to 28 Dec): the admission voucher now binds the agent id and all the terms (the admission interface id changed from `0xcbba48d1` to `0xb9020d8e`; `admissionDigest` takes the agent id); the admitter cannot accept the job it screens; a listing dies when control changes; a sale reverts if a job is opened during payment or payout; a sale judges token payouts by balance only; a helper job's budget is released for whatever returns to the poster; `JobStats` counts a counterparty only when it paid; funds can no longer be stuck after a late `finalize` or a lapsed job (appeal bond and case fee); the client approves only the configured market or arbiter and never an unlimited amount; EIP-7702 account handling is stated in 9.6; `annotate` kind 4 is refused unless the job is Disputed or ended by a ruling; `reserve` refuses the arbiter and panel members.
- Validator salt grinding closed: `ValidationArbiter.pinSalt` gives one salt per job (poster or worker, only when the plain slot is held by someone else); plain `rule` then reverts.

**From our own reviews:** `closeStuckCase` marks the round closed (no late seating or double credit of the appeal bond); a failed appeal round applies the round-1 outcome while the ruling window is open; `detachAgent` only removes a job from `openJobsOf` (the job keeps its agent id and still writes feedback); jury pool dilution, eligibility as of the draw request, a late random word not used, the sink cannot post or accept; payouts and withdrawals judged by balance, never the return value; SplitWorker non-reentrant with a rescue path; `outcomeOf(id)` on the core so a reader can tell an approved payment from a silence payment, and a separate `silence` counter in `JobStats`.

**Deploy size.** `via_ir = true` is set: `TokyoWork` is 23,218 bytes on chain (limit 24,576), guarded by a test in `Ids.t.sol`. Tests that move the clock must read `vm.getBlockTimestamp()`.

## Not done, by design (stated in the drafts)
Fee on payout only (cannot be detected); selective non-reveal (priced by `missedSlash`); equivocation proven after a round settles cannot change that round (the appeal window is the remedy); a sybil flood after round 1 can still make an appeal draw fail (the stuck-case close returns the bond and the first outcome stands); one control NFT can control several agents (documented); no way to take native token back out of the VRF source; no `postSub` for a team contract. Not built: a sale page that lists detached jobs; write path for an ERC-8183 adapter; ERC-7579/7710 hooks; royalty pass-through in the sale; other binding standards.

## Next
Outside review of v0.7, then a decision on submitting to the ERC repository.
