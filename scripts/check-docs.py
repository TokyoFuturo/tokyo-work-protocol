#!/usr/bin/env python3
"""Doc drift check: every camelCase / PascalCase code name in backticks in the drafts must exist in the Solidity or client source.
Run from the release folder: python3 scripts/check-docs.py   (exit 1 lists the names that do not exist)."""
import re, sys, glob, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
src = "\n".join(p.read_text() for p in list(root.glob("reference/src/**/*.sol")) + list(root.glob("client/src/*.ts")))
names = set(re.findall(r"[A-Za-z_][A-Za-z0-9_]*", src))
# Allowed on purpose: other standards' field names, off-chain JSON fields of the job/delivery/rejection formats, test file names, and spec shorthand (rejectedAt and disputedAt are stateAt at that time; bindingHash, metaHash, uriHash, agentTokenOwner are parts of the snapshot in the text).
# words that are prose, other standards, or ERC-8004/8217/721 names that live outside this repo
outside = set("""setMetadata getMetadata agentWallet agentURI ownerOf supportsInterface balanceOf approve transferFrom safeTransferFrom isValidSignature staticcall delegatecall
giveFeedback readFeedback getAgentWallet setAgentWallet MetadataSet giveFeedback getSummary tokenURI tokenId chainId msg sender timestamp selfdestruct keccak256 abi encode
isMember AgentHandover DeepInvariant GasPaths HandoverInvariant SnapshotVectors V072BindingTest arXiv
agentTokenOwner bindingHash metaHash uriHash clientAddress feedbackHash feedbackURI valueDecimals hashStruct setApprovalForAll createJob setBudget claimRefund
disputedAt rejectedAt evidenceUri specHash testUri mediaType ERC20 ERC721 ERC165 ERC1271 ERC8004 ERC8183 ERC8217 GitHub USDG OUSD JavaScript TypeScript""".split())
bad = {}
for f in ("DRAFT-ERC.md", "DRAFT-HANDOVER-ERC.md"):
    for i, line in enumerate((root / f).read_text().splitlines(), 1):
        for tok in re.findall(r"`([^`\n]+)`", line):
            for w in re.findall(r"[A-Za-z_][A-Za-z0-9_]*", tok):
                if w in names or w in outside or len(w) < 5: continue
                if not (re.search(r"[a-z][A-Z]", w) or re.match(r"^[A-Z][a-z]+[A-Z]", w)): continue   # camelCase / PascalCase only
                bad.setdefault(w, []).append(f"{f}:{i}")
for w, where in sorted(bad.items()): print(f"{w}: {', '.join(where[:3])}")
print(f"{len(bad)} unknown names"); sys.exit(1 if bad else 0)
