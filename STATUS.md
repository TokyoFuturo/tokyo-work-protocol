# Status and scope (v0.6, 26 Dec 2026)

## What is built and checked
- A work-escrow interface (`ITokyoWork`) with a reference implementation (`TokyoWork`): no admin, no owner, no pause, no upgrade; every status has an exit that anyone can call.
- A binding N-of-M panel arbiter (`PanelArbiter`) and an ERC-8004 validation arbiter (`ValidationArbiter`).
- **New in v0.6:** a sub-job (helper job) that ends with its whole reward returned (cancelled, expired, or lowered by a tender award) now gives that amount back to the worker's hiring budget; before, the budget only ever went down. Found by an outside reader of the forum thread; a test reproduced it before the fix. Text of 9.2 and 9.1 updated.
- **New in v0.5:** `JuryArbiter`, a separate arbiter with commit-reveal votes, a pluggable randomness source, appeal to a fresh panel, and slashing for equivocation and missed reveals; and `ChainlinkVrfSource`, an adapter that lets it draw from a Chainlink VRF v2.5 wrapper. See "Companion arbiter" in `DRAFT-ERC.md`.
- A handover layer for NFT-controlled agents (`AgentControl`, `AgentSale`, snapshot vectors).
- A TypeScript client and MCP tool definitions that build unsigned transactions only (`client/`).
- **Checks run on this tree:** 245 Foundry tests pass (29 suites); 3 more are fork tests that run only when a read-only RPC URL is given (all passed once against Base, see `REVIEW-NOTES.md`); the market's and the jury's stateful invariants passed 1000 runs of depth 200 on the v0.6 contract code (with and without a fee-on-transfer token); 5 client tests against a local anvil pass. Earlier versions also had deep invariant runs and mutation checks; the v0.5 mutation result for `JuryArbiter` is in `REVIEW-NOTES.md`.

## Scope: what this is and is not
- A **proposed standard**, open for review, CC0. Not audited. No outside human has reviewed it yet. Review so far: our own tests and AI reviewers working from briefs.
- Reference code only. Nothing is deployed to a public network by us for this standard.
- It builds on ERC-8004, ERC-8217 and ERC-8469 (all Drafts by other authors, re-read 25 Dec 2026) and sits beside ERC-8183, ERC-8195 and ERC-8194.

## Next
- Outside review, then a test-network run (`TESTNET-RUNBOOK.md`), then a decision on submitting to the ERC repository.
- Not built: write path for an ERC-8183 adapter; ERC-7579/7710 hooks; royalty pass-through in the sale; other binding standards.
