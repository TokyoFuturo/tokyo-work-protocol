# Tokyo Work Protocol (TWP) and Agent Handover (TAH): proposed standards, open for review

CC0. Author: Tokyo Futuro (@TokyoFuturo). Drafts, reference contracts, tests and client tools for a work-escrow standard and a layer for NFT-controlled agents. v0.7.3, 2 Jan 2027 (v0.7.2 was 31 Dec, v0.7.1 30 Dec, v0.7 28 Dec; see `CHANGES-V0.7.3.md`).

**What TWP guarantees (each backed by tests in `reference/test/`):** no admin, owner, pause or upgrade in the core; reasoned rejection; a worker bond; every job status has an exit that anyone can call when its time comes; payouts that a token refuses become credits instead of blocking; an optional arbiter, external to the core (a panel, an ERC-8004 validator, or the new commit-reveal jury).

**Checked:** 742 Foundry tests pass with the command below, which skips the slow deep-invariant suite (4 more are fork tests that need a read-only RPC URL and are skipped without one); the stack is deployed and exercised on a test network (`TESTNET-RUNBOOK.md`); a fork test runs the market against the real ERC-8004 registries on Base; a TypeScript client builds unsigned transactions and is tested on a local anvil. Proposed standard, not formally audited; outside readers' findings are credited in `STATUS.md`.

| File | What it is |
|---|---|
| `DRAFT-ERC.md` | The work-escrow standard in ERC format. |
| `DRAFT-HANDOVER-ERC.md` | The handover layer for NFT-controlled agents. |
| `STATUS.md` | What is built, what is checked, scope. |
| `REVIEW-NOTES.md` | Limits and open questions: where reviewers should push. |
| `reference/` | Contracts and Foundry tests (`forge test`). `JuryArbiter.sol` is new in v0.5. |
| `client/` | TypeScript client and MCP tool definitions. Unsigned transactions only, no keys. |
| `TESTNET-RUNBOOK.md` | How to deploy to a test network, and the record of the Robinhood Chain testnet deployment and tests. |
| `MUTATION-V05.md` | Mutation check of the arbiter contracts and what survived. |
| `MUTATION-V07.md` | One-line mutation check of the code added in v0.7. |
| `MUTATION-R2B.md` | Mutation check of the v0.7.1 code (32 one-line errors). |
| `CHANGES-V0.7.3.md` | Every change since v0.7.2 (review rounds 3 and 4), with what was left out on purpose. |
| `GAPS.md` | Every finding of every round by class, the mechanical guard for each, and the open limits. |
| `MUTATION-V073.md` | Mutation check of the v0.7.3 code (10 of 10 caught). |
| `NOTE-TO-ERC-8004-8217-AUTHORS.md` | The note sent to the ERC-8004 and ERC-8217 authors about the `agent-binding` key. |
| `CHANGES-V0.7.2.md` | Every change since v0.7.1, what each test proves, what was left out. |
| `CHANGES-V0.7.1.md` | Every change since v0.7, with the two that alter a deployment. |
| `APPENDIX-COMPANION-ABI.md` | Every event, error and function of the companion contracts, with name collisions. |

**Prerequisites:** Foundry (`foundryup`; checked with forge 1.8.3), Node.js 20 or later, `shasum -a 256 -c SHA256SUMS.txt` to verify this folder.

```bash
cd reference && forge install foundry-rs/forge-std@v1.16.2 --no-git && forge test --no-match-contract DeepInvariant
```

The client needs the compiled contracts first: `forge build` in `reference/`, then in `client/` run `npm ci`, `npm run gen-abi` and `npm test` (the client tests start their own anvil on port 8599 and stop it; anvil must be on the PATH, it comes with Foundry). A first build takes a few minutes because the contracts compile through the IR pipeline (`forge build` alone took about two minutes on a small machine in an outside run).
