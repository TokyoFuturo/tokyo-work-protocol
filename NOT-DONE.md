# What we have not done (v0.4, 24 Dec 2026)

This box travels with every copy of the drafts. It is not a disclaimer to hide behind; it is the list a reviewer should start from.

- **No audit.** No paid or outside human audit of any contract. The reference code is unaudited and not deployed anywhere.
- **Review so far:** the author's own tests (169 Foundry tests); AI reviewers working from briefs (two rounds on the work escrow, one on the handover contracts, and in v0.2 three more on interoperability, positioning and test strength); a mutation check of 50 single-line changes (the first suite missed 19; the added tests catch all but three guards with no reachable exploit); one static-analysis run on the final v0.2 sources (Slither 0.11.4, no high-severity results); the editors' markdown linter on both drafts (zero errors). No outside human has reviewed either draft.
- **One implementation each.** Nobody else has implemented either interface. No interoperability has been tested against another team's code.
- **Not adopted by anyone.** No project uses either draft. The live Tokyo job board does **not** conform to the work-escrow draft (it has an admin, a signer voucher, per-token caps and no credit fallback).
- **Prior art exists.** ERC-8217 and ERC-8323 (NFT-bound ERC-8004 agents), ERC-8004, ERC-8183 and ERC-8195 (agent work and task markets), ERC-6551 (token-bound accounts) are Drafts or in Review by other authors. These drafts are proposals that build on or sit beside them, not replacements and not firsts.
- **Interfaces we depend on were read from drafts** (ERC-8004, ERC-8217, ERC-8469) on 24 Dec 2026 and may change; final texts must be re-read before submission.
- **Not built, only mapped or noted:** an ERC-8183 evaluator facade (a mapping table is in the draft instead), ERC-7579 and ERC-7710 hooks, ERC-2981 royalty pass-through in the sale, ERC-6551 balance commitments in the snapshot, other binding standards (ERC-8323, ERC-1155, ERC-6909). The reference `ValidationArbiter` and `SplitWorker` are examples, not tested against a live validation registry.
- **Known limits are listed** in each draft's Security Considerations (for the handover draft: the unobserved A to B to A round trip; the snapshot covers only what it lists; ERC-8217 does not say who holds the ERC-8004 token of a bound agent).
- **Test limits:** the default invariant runs are shallow (100 runs of depth 100); the deep suites were run at 1000 runs of depth 200 on the v0.4 code (4 suites, no failures). A hand-written mutation run of 35 small injected errors across the core, the sale, `JobStats` and the adapter left 7 alive at first; 5 exposed missing edge tests (now added) and 2 are equivalent changes that cannot alter behaviour. Shallow invariants alone miss such errors, which targeted tests catch. Nothing was formally verified. Nothing was formally verified.
- **Numbers are not claims.** Nothing in the drafts states adoption, volume or user figures.

## v0.3 additions and their limits

- The ERC-8183 adapter is read-only. A write path (a poster funding through 8183 and a worker accepting through TWP) is not built; 8183's single evaluator and its lack of a worker bond do not map onto TWP's exits without losing them.
- `JobStats` counts what anyone chooses to record. A job nobody records is not counted. It is a reading aid, not a trust score, and it cannot tell two wallets of one person apart.
- `bindingHashOf` is read from the ERC-8217 singleton as defined today; if that draft changes the call, the snapshot reads zero for it and the buyer is told nothing. Re-check ERC-8217 before submission.
- No outside human has reviewed any of it and it is not audited.

## v0.4

- v0.4 fixes the findings of our own internal AI audit (see `KNOWN-ISSUES.md`). That audit is not an outside review. No outside human has reviewed any of it and it is not audited.
- Two fixes depend on the behaviour of the real ERC-8004 and ERC-8217 contracts, which we have not tested against.
- The core interface id changed (`0xa3cc1306`) because `workerBpsOf` was added; anything built on v0.3 needs to be redone.
