# Tokyo Work Protocol (TWP) and Agent Handover (TAH): proposed standards, open for review

CC0. Author: Tokyo Futuro (@TokyoFuturo). Drafts, reference contracts, tests and client tools for a work-escrow standard and a layer for NFT-controlled agents. v0.6, 26 Dec 2026.

**What TWP guarantees (each backed by tests in `reference/test/`):** no admin, owner, pause or upgrade in the core; reasoned rejection; a worker bond; every job status has an exit that anyone can call when its time comes; payouts that a token refuses become credits instead of blocking; an optional arbiter, external to the core (a panel, an ERC-8004 validator, or the new commit-reveal jury).

**Checked:** 245 Foundry tests pass (3 more are fork tests that need a read-only RPC); a fork test runs the market against the real ERC-8004 registries on Base; a TypeScript client builds unsigned transactions and is tested on a local anvil. Proposed standard, not audited, no outside review yet: see `STATUS.md`.

| File | What it is |
|---|---|
| `DRAFT-ERC.md` | The work-escrow standard in ERC format. |
| `DRAFT-HANDOVER-ERC.md` | The handover layer for NFT-controlled agents. |
| `STATUS.md` | What is built, what is checked, scope. |
| `REVIEW-NOTES.md` | Limits and open questions: where reviewers should push. |
| `reference/` | Contracts and Foundry tests (`forge test`). `JuryArbiter.sol` is new in v0.5. |
| `client/` | TypeScript client and MCP tool definitions. Unsigned transactions only, no keys. |
| `TESTNET-RUNBOOK.md` | Deploy and verify steps for a test network (nothing executed). |
| `MUTATION-V05.md` | Mutation check of the arbiter contracts and what survived. |

```bash
cd reference && forge install foundry-rs/forge-std --no-git && forge test --no-match-contract DeepInvariant
```

The client needs the compiled contracts first: `forge build` in `reference/`, then in `client/` run `npm install`, `npm run gen-abi` and `npm test` (local anvil required).
