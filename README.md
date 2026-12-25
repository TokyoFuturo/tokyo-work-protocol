# Tokyo Work Protocol and Agent Handover (v0.4, drafts)

Two proposed ERC drafts by Tokyo Futuro (@TokyoFuturo), with reference code and tests.

| File | What it is |
|---|---|
| `DRAFT-ERC.md` | **Tokyo Work Protocol**: job escrow with bonds, reasoned rejection, optional disputes and an exit anyone can call from every status. Builds on ERC-8004. |
| `DRAFT-HANDOVER-ERC.md` | **Agent Handover**: control epochs, epoch-bound operators and a snapshot-checked, single-transaction sale for ERC-8004 agents controlled by an NFT (ERC-8217). |
| `KNOWN-ISSUES.md` | What is still wrong or unproven in v0.4, and what changed since v0.3. |
| `NOT-DONE.md` | What we have not done. Start here if you are reviewing. |
| `assets/schemas/` | JSON Schemas for the job spec, delivery and rejection texts. |
| `reference/` | Solidity reference code and Foundry tests. |

These are proposals, not standards. Nothing here is audited, deployed or adopted by anyone. We would like review, objections and independent implementations.

```bash
cd reference && forge install foundry-rs/forge-std --no-git && forge test
```

Documents and code are released under CC0 1.0.
