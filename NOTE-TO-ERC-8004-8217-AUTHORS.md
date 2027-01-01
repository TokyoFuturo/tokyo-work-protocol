# Note for the ERC-8004 and ERC-8217 authors (corrected 2 Jan 2027; POSTED 2 Jan 2027 as post #41 on the ERC-8217 thread, topic 28339, by the TokyoFuturo account)

**Correction of the first draft:** it said the claim was tested on a Base fork against the real registry. It was not: our tests use a mock registry. The claim below rests on reading the reference registry source (`IdentityRegistryUpgradeable.sol`, `setMetadata`), and says so.

---

**The reserved `agent-binding` key: ERC-8217's MUST versus the ERC-8004 reference registry**

ERC-8217 says an implementation MUST treat `agent-binding` as a reserved key and prevent untrusted callers from overwriting it, and that bindings are immutable. In the ERC-8004 reference registry (`IdentityRegistryUpgradeable.sol`) the only reserved key is `agentWallet`. `setMetadata` takes any other key from the token's owner or an approved operator, so the owner can overwrite `agent-binding` with any bytes, or with empty bytes, after it was written. An erased record and a record that was never written read the same through `getMetadata`.

We read the source; we have not checked every deployment.

Why it matters: a reader that trusts the record (an indexer that verifies once, a market, a wallet) can be misled by a record the token owner rewrote. In our handover draft, a companion to ERC-8004 and ERC-8217, `bindingOf` on the canonical singleton is the authority and the record is only a hint, so this does not affect us, but other readers may not do that.

Two possible fixes:
(a) the ERC-8004 registry reserves `agent-binding` next to `agentWallet`, writable only by the binding contract; or
(b) ERC-8217 says the record is a discovery hint, that `bindingOf` on the canonical singleton is the authority, and that readers must not take a missing or changed record as proof that an agent is unbound.

(a) is the real fix; (b) is a one-line spec change.

Reference implementation (CC0): https://github.com/TokyoFuturo/tokyo-work-protocol
