---
eip: <to be assigned>
title: Agent Handover
description: Control epochs, epoch-bound operators and a snapshot-checked, single-transaction sale for ERC-8004 agents controlled by an NFT.
author: Tokyo Futuro (@TokyoFuturo)
discussions-to: <to be created after approval>
status: Draft
type: Standards Track
category: ERC
created: <date of submission>
requires: 20, 165, 721, 8004, 8217
---


## Abstract

[ERC-8004](./eip-8004.md) gives an agent an on-chain identity that is an [ERC-721](./eip-721.md). [ERC-8217](./eip-8217.md) (Draft) binds that identity to a controlling NFT. Neither says what happens to the agent's authority, delegated keys and in-flight work when control of the NFT changes hands: ERC-8004 clears only the agent wallet on transfer, and ERC-8217 states that it "does not standardize authorization rules inside the binding contract". This draft defines (1) a **control epoch**, a counter of how many controllers an agent has had, with timestamps; (2) **epoch-bound operators**, delegations that stop working automatically when the epoch changes; (3) a **single-transaction sale** in which the buyer commits to a hash of the agent's state, and the purchase reverts if that state changed; and (4) a one-function interface by which a work market reports an agent's open jobs so a sale can refuse while work is in flight. It does not define how an NFT points to an agent, holds no keys, and has no owner, admin or upgrade path.

## Motivation

All statements below were read from the ERC texts on 24 Dec 2026 (`ethereum/ERCs`, master).

- **A sale today transfers more than the buyer can see.** ERC-8004 states that when the agent is transferred, `agentWallet` is cleared and must be re-verified. Nothing else is cleared: operators approved through other mechanisms, standing approvals, open jobs and delegated keys all stay where they were.
- **The bait-and-switch is acknowledged and left to marketplaces.** [ERC-6551](./eip-6551.md)'s fraud-prevention section says marketplaces SHOULD implement protection against sellers who empty an account before a sale. A protocol-level answer does not exist for agents.
- **A record is read as if one operator earned it.** ERC-8004 keeps feedback on the agent id across transfers. A reader cannot tell which part of a history was earned under which controller.
- **Delegation standards do not know about sales.** [ERC-4337](./eip-4337.md), 7579, 7710 and 7715 define delegation; none of those read for this draft revokes on a transfer of the controlling NFT.

## Specification

The key words MUST, MUST NOT, SHOULD and MAY are to be interpreted as in RFC 2119 and RFC 8174.

### 1. Controller

An **agent** is an ERC-8004 agent id. Its **control token** is found in two reads, both with a gas cap. First the configured singleton is asked `bindingOf(agentId)`; when it answers, the singleton decides and the ERC-8004 metadata record `agent-binding` is not consulted (that record is writable by the owner of the ERC-8004 token, who need not be the controller of a bound agent, so it must never be able to switch a controller off; v0.7.2 read it first and a one-byte write by that owner disabled the controller). Only when the singleton says the agent is unknown is the record `agent-binding` (ERC-8217: exactly the 20-byte address of the canonical binding contract), read with `getMetadata(agentId, "agent-binding")`: a record that cannot be read cleanly, that holds anything other than 20 bytes, that names another binding contract, or that names this singleton while the singleton says "unknown", makes the agent **unsupported** (it is bound somewhere this version does not read and must not look unbound); no record means the agent is unbound and its ERC-8004 token controls it. The answer of the singleton is read as follows. Any other outcome than these three is "unsupported":

1. The call succeeds and returns exactly 96 bytes (a struct of `standard`, `boundAddress`, `tokenId`) whose `standard` is `0` (ERC-721) and whose `boundAddress` word is a clean address (high 96 bits zero): the control token is `(boundAddress, tokenId)`.
2. The call reverts with exactly the error `UnknownAgent(uint256)` carrying **this agent's id** (selector and id are both checked; an `UnknownAgent` for another id is unsupported) and the record does not name the singleton (a record that names it while the singleton says "unknown" is inconsistent and unsupported), or there is no code at the singleton (or none is configured): the agent is **unbound** and the control token is the ERC-8004 agent token itself. A binding that names the agent's own ERC-8004 token (`boundAddress` the registry, `tokenId` the agent id) is a binding like any other: it resolves to the same control token, but it is a registration and keeps its binding hash (section 4).
3. Everything else is **unsupported**: a standard other than ERC-721, an answer of any other length, a dirty address word, any other revert (including `UnknownAgent` for another id), running out of gas, or no answer. In particular a failed or starved read MUST NOT be read as "unbound".

The record is used only to refuse, never to admit: a singleton that answers for an agent whose record is absent is still read (ERC-8217 requires the record, so that state means a non-compliant deployment, which the operator of this control contract chose to trust by configuring it). Only the first 96 bytes of the record answer are copied, so a long value costs nothing.

For an unsupported agent `controlToken` reverts (`Unsupported`), `controllerOf` returns `address(0)`, `isOperator` is false, `epochOf` returns the last recorded epoch, and `sync` reverts `Unreadable`. The **controller** is `ownerOf(tokenId)` of the control token, read live with a gas cap: the answer MUST be exactly 32 bytes, the high 96 bits MUST be zero and the owner MUST NOT be `address(0)`; otherwise the controller reads as `address(0)`, and `address(0)` can never grant anything.

### 2. Epochs

- `epochOf(agentId)` returns the last recorded epoch, plus one if the live controller differs from the last recorded one or nothing has been recorded. It therefore shows an unsynced transfer immediately.
- `sync(agentId)` is open to any caller. If the live controller differs from the recorded one it increments the epoch, records the time, and emits `ControlChanged(agentId, epoch, controller, previousController)`. If the controller cannot be read cleanly (section 1) it reverts `Unreadable` and records nothing, so a caller cannot manufacture an epoch change by supplying too little gas. `isStale(agentId)` is false when the controller is unreadable. `epochAt` uses a binary search over the recorded changes.
- `epochAt(agentId, t)` returns the epoch in force at `t` according to recorded changes (0 before the first). It is exact only for changes that were synced. **A transfer that is never synced leaves no timestamp.** Every state-changing function in this draft syncs first, so any grant, listing or sale records the change; a reader that needs exact history SHOULD call `sync` through a keeper. `isStale(agentId)` tells whether a change is unrecorded.

### 3. Operators

The controller MAY grant an operator for a `scope` (`bytes32`, application-defined; `0` is a wildcard) until `expiresAt` (in the future, at most 365 days). The grant stores the epoch in force. `isOperator(agentId, operator, scope)` returns true only if a grant for that exact scope, or a wildcard grant (scope 0), exists, was made in the **current** epoch, and has not expired; a stale specific grant does not hide a valid wildcard. `revokeOperator(scope)` removes only the grant stored under that scope: revoking a specific scope does not remove a wildcard grant (revoke scope 0 for that). A grant therefore dies when control changes hands, and it does not come back if the NFT returns to its earlier owner. Only the controller (after `sync`) can grant or revoke; both operations increment `operatorChanges(agentId)`, which the snapshot (section 4) includes. Applications that rely on an operator MUST call `isOperator` at use time; nothing here forces other contracts to do so.

### 4. Single-transaction sale and snapshot

`snapshotOf(agentId, markets[], metadataKeys[])` is the hash `keccak256(abi.encode(who, state, work, listing))` of four 32-byte hashes, each defined exactly as follows (an implementation that hashes differently is not conforming, because a buyer's client must be able to compute the same value off chain):

- `who = keccak256(abi.encode(chainid, sale, agentId, nft, tokenId, controller, agentTokenOwner, bindingHash))`: the sale contract, the control token's contract and id (zero for an unsupported agent), the controller (zero if unreadable), the current owner of the ERC-8004 token, and `bindingHash`, the ERC-8217 singleton's `bindingHashOf(agentId)` (zero if there is no singleton or the singleton reverts exactly `UnknownAgent(agentId)`, that is, the agent is unbound; an agent bound to its own ERC-8004 token keeps the hash), so a buyer also pins the binding's standard, bound address and token id, and not only the token it resolves to. The hash does not contain the agent id (the ERC-8217 preimage has none), so it pins the binding record, not which agent it was registered for: the agent id is pinned by the other fields of `who`. Any other failure of the call (another revert, running out of gas, a short answer) MUST make `snapshotOf`, `list` and `buy` revert (`BadListing`): a hash that cannot be read cannot be vouched for, and must not hash like "no registration".
- `state = keccak256(abi.encode(epoch, operatorChanges, agentWallet, uriHash, metaHash))`: `agentWallet` is the ERC-8004 `getAgentWallet` (zero if the call fails); `uriHash = keccak256(returndata of tokenURI(agentId))`; `metaHash` starts at `0x00` and (the key `agentWallet` MUST be refused with `BadListing`: the ERC-8004 registry clears it on every transfer, so a buyer who pinned it could never complete the purchase; the wallet is already pinned in `agentWallet` above), for each listed key in order, becomes `keccak256(abi.encode(metaHash, key, keccak256(returndata of getMetadata(agentId, key))))`. A `tokenURI` or `getMetadata` call that fails MUST make the function revert (`BadListing`): a value that cannot be read cannot be vouched for. Metadata keys the buyer did not list are not covered.
- `work = keccak256(abi.encode(markets, open, detached))`, where `open[i]` is `openJobsOf(agentId)` and `detached[i]` is `detachedCountOf(agentId)` of `markets[i]`. `detachedCountOf` is a count that only goes up: every time the market moves a job off the agent (`detachAgent`) it adds one. It is in the snapshot because a job can leave the open count after the buyer looked (for example when an operator grant has run out and the seller detaches the job), and the open count alone would then look unchanged. A market that cannot answer either call MUST make the call revert (`OpenJobs` or `BadListing`): an unanswered market is not vouched for.
- `listing = keccak256(abi.encode(seller, token, price, expiresAt, onlyBuyer))` of the live listing (all zero if none).

**Test vector.** Inputs: chain id 4663, sale `0x1111…1111`, agent id 7, control token `0x2222…2222` id 99, controller `0x3333…3333`, ERC-8004 token owner `0x4444…4444`, `bindingHash` `0x00…ab`, epoch 2, operator changes 3, agent wallet `0x4444…4444`; `tokenURI` returns the ABI-encoded string `"ipfs://good"`; one listed key `"k"` whose `getMetadata` returns the ABI-encoded bytes `0xdeadbeef`; markets `[0x1111…1111, 0x2222…2222]` reporting 0 and 1 open jobs; listing (seller `0x3333…3333`, token `0x2222…2222`, price 1000000, expiry timestamp 1800086400, no `onlyBuyer`). Results (computed with `cast`, not with the reference code):

- `who = 0x6dcf85fcb29c2e1d37f7324ffd4fadf5f2483445a7ef1acf948bcacde13da4d4`
- `state = 0x3d405c89dbb5ec2c712a50779b195527809f430e38709574352a116f7dcf36f9`
- `work = 0xf0e96f39232bb2c4b79653a9ac9b9d34c03fda20c820e59a1133b9ed02d2043d` (with `detached = [2, 0]`)
- `listing = 0x807d9c4091b896e03122529406b298c7834027480acbe0f071dd2a71e1d8690f`
- `snapshot = 0x2e929af8b33d7ec3e83b7966bae6db1635b0517292dba499e53c066389a3f3a4`

The reference repeats this in `test/SnapshotVectors.t.sol`.

- `list(agentId, token, price, expiresAt, onlyBuyer)`: the controller lists (`token == address(0)` means the price is in ETH), having approved the sale contract for the control token (ERC-721 approval or approval-for-all). Expiry is at most 30 days. The sale contract MUST NOT take custody of the NFT.
- `buy(agentId, expectedSnapshot, markets, metadataKeys, maxPrice)` (payable): the buyer's call MUST revert unless: the listing is live and not expired; the buyer is allowed (`onlyBuyer`) and is not the seller; `price ≤ maxPrice`; the seller is still the controller; the live snapshot (computed with the same `markets` and `metadataKeys`) equals `expectedSnapshot`; and **no listed market reports an open job**. When the control token is a bound NFT (it is not the ERC-8004 token itself), the seller MUST also own the ERC-8004 token (`AgentTokenNotWithSeller`), MUST have approved the sale contract for it (`NotApproved`), and **both tokens move to the buyer in the same call**, each move verified afterwards (`Stale` if the buyer does not end up owning it), because the owner of the ERC-8004 token keeps authority over the agent URI, metadata and wallet and a sale that left it with the seller would sell nothing. The sale pulls the price (for a token: balance-delta, no fee-on-transfer; for ETH: `msg.value` MUST equal the price and a token sale MUST receive no ETH), moves the token or tokens with `transferFrom`, syncs, emits `AgentSold`, and pays the seller. If the payment to the seller cannot be sent (a token that refuses, or an ETH recipient that reverts or burns gas) it MUST become a credit that the seller can withdraw to any address, and it MUST NOT block the sale; the ETH send is capped in gas. A reentrancy lock MUST cover every state-changing function.
- `cancel(agentId)`: the seller at any time; anyone once the listing has expired, or when the seller no longer controls the agent *and the controller can be read*. If the controller is unreadable (an unsupported or re-pointed binding), a stranger MUST NOT be able to cancel a live listing.
- **Check order and what is pinned.** A `buy` MUST compare the snapshot before it moves any money, and MUST compare the URI and listed-metadata hash again after the payment and handover steps, reverting `Stale` if they changed, so that a payment token or control NFT that calls back cannot change what the buyer paid for. If the price token or control NFT is hostile, the sale can fail; it cannot succeed with different content than the snapshot. A single-transaction sale is not a trust-free sale: the contracts it calls (the price token, the control NFT, the ERC-8004 registry, the binding) are part of what the buyer trusts.
- Because the epoch and the operator count are in the snapshot, any operator change, any wallet change and any change in the number of open jobs after the buyer read the snapshot (a job that is accepted and finished between the read and the buy leaves the count unchanged) make the purchase fail; the buyer re-reads, decides, and tries again. The epoch change at sale voids every operator the seller granted.

### 5. Work markets

A work market that wants its jobs to block a sale MUST implement `detachedCountOf(uint256 agentId) returns (uint256)` (a count that never goes down, see the snapshot) and `openJobsOf(uint256 agentId) returns (uint256)` ([ERC-165](./eip-165.md) id of `ITokyoWorkAgentJobs` in the reference), returning the number of jobs accepted with that agent id and not yet in a terminal status. The count MUST be kept by the market itself, with no external call, so that a hostile contract cannot make it fail. The reference work market (the Tokyo Work Protocol draft) does this, and uses the control registry the other way too: with `agentControl()` set, the controller or an operator granted the scope `keccak256("twp.accept")` may accept jobs as that agent, and a sale then voids that grant.

### 6. Events
`ControlChanged`, `OperatorGranted`, `OperatorRevoked`, `Listed`, `ListingCancelled`, `AgentSold(agentId, seller, buyer, token, price, epochBefore, epochAfter, snapshot)`, `Credited(agentId, token, to, amount)`, `Withdrawn`. `AgentSold` is the public handover record.

### 7. Interface (normative)

The Solidity below is normative; where the reference implementation disagrees with it or with the text, the implementation is wrong. ERC-165 ids: `IAgentControl` `0x05d7ceea`, `IAgentSale` `0x77bf82fd` (pinned by a test).

```solidity
// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

/// @title Agent Handover: control epochs, epoch-bound operators and a single-transaction sale for ERC-8004 agents controlled by an NFT.
/// @notice Working title "Tokyo Agent Handover" (TAH). Draft, unaudited, not submitted. Number-free.
///         It does not define how an NFT points to an agent (ERC-8004 and ERC-8217 do that). It defines what happens to the agent when control of that NFT changes hands.
interface IAgentControl {
    event ControlChanged(uint256 indexed agentId, uint64 indexed epoch, address indexed controller, address previousController);
    event OperatorGranted(uint256 indexed agentId, address indexed operator, bytes32 scope, uint64 epoch, uint64 expiresAt);
    event OperatorRevoked(uint256 indexed agentId, address indexed operator, bytes32 scope);

    error NotController();
    error Unsupported();      // the agent's binding is not an ERC-721 token
    error BadExpiry();
    error BadOperator();      // grantOperator: the zero address cannot be an operator
    error Unreadable();       // `sync` refuses to record a change of controller it could not read cleanly (starved gas, a hostile or broken token)

    /// @notice The ERC-721 whose owner controls the agent: the ERC-8217 bound token if the agent has an ERC721 binding, otherwise the ERC-8004 agent token itself.
    function controlToken(uint256 agentId) external view returns (address nft, uint256 tokenId);
    /// @notice Current controller, read live from `controlToken`'s `ownerOf`. Zero if it cannot be read cleanly (call failed, wrong length, dirty address word, zero owner) or the binding is of an unsupported standard (`controlToken` itself reverts `Unsupported` in that case). Never reverts for that reason.
    function controllerOf(uint256 agentId) external view returns (address);
    /// @notice The epoch as of now: the last recorded epoch, plus one if the live controller differs from the last recorded one. Starts at 1 at the first `sync`.
    function epochOf(uint256 agentId) external view returns (uint64);
    /// @notice True if the live controller differs from the last recorded one (a transfer happened and nobody has called `sync`).
    function isStale(uint256 agentId) external view returns (bool);
    /// @notice The epoch that was in force at time `t` according to the recorded changes. Exact for every change that was synced; a transfer that nobody synced is not visible until it is.
    function epochAt(uint256 agentId, uint64 t) external view returns (uint64);
    /// @notice Anyone may record a change of controller. Every state-changing function below calls it first. Reverts `Unreadable` instead of recording when the controller cannot be read cleanly, so a caller cannot manufacture an epoch change by starving gas.
    function sync(uint256 agentId) external returns (uint64 epoch);

    /// @notice The controller lets `operator` act for the agent for `scope` (an application-defined tag, `bytes32(0)` = any) until `expiresAt`. Void automatically when the epoch changes.
    function grantOperator(uint256 agentId, address operator, bytes32 scope, uint64 expiresAt) external;
    /// @notice Removes exactly the grant stored under `scope`. A wildcard grant (scope 0) is a separate grant: revoking a specific scope does NOT remove it; revoke scope 0 to remove it.
    function revokeOperator(uint256 agentId, address operator, bytes32 scope) external;
    function isOperator(uint256 agentId, address operator, bytes32 scope) external view returns (bool);
    /// @notice Number of grants and revocations ever made for the agent. Part of the sale snapshot, so a change after the buyer looked is detected.
    function operatorChanges(uint256 agentId) external view returns (uint256);
}

interface IAgentSale {
    struct Listing { address seller; address token; uint256 price; uint64 expiresAt; address onlyBuyer; }

    event Listed(uint256 indexed agentId, address indexed seller, address token, uint256 price, uint64 expiresAt, address onlyBuyer);
    event ListingCancelled(uint256 indexed agentId, address indexed by);
    /// @notice The public record of a handover. `snapshot` is the hash the buyer committed to; `epochAfter` is the new epoch.
    event AgentSold(uint256 indexed agentId, address indexed seller, address indexed buyer, address token, uint256 price, uint64 epochBefore, uint64 epochAfter, bytes32 snapshot);
    event Credited(uint256 indexed agentId, address indexed token, address indexed to, uint256 amount);
    event Withdrawn(address indexed token, address indexed account, address to, uint256 amount);

    error NotSeller();
    error NoListing();
    error ListingExpired();
    error NotForYou();
    error SnapshotMismatch(bytes32 expected, bytes32 actual);
    error OpenJobs(address market, uint256 count);
    error PriceTooHigh();
    error BadListing();
    error NotApproved();      // the sale contract is not approved to move the control token
    error AgentTokenNotWithSeller(); // the control token is a bound NFT, so the seller must own the ERC-8004 token too (it is handed over in the same purchase)
    error Stale();            // the listing's seller no longer controls the agent
    error BadToken();
    error Insolvent();
    error Reentrant();
    error NothingOwed();

    function control() external view returns (IAgentControl);
    function listingOf(uint256 agentId) external view returns (Listing memory);
    /// @notice The state the buyer is buying, as a hash: agent id, control token (contract and id), controller, the ERC-8004 token's own owner, epoch, operator changes, ERC-8004 `agentWallet`, the hash of the agent URI (`tokenURI`), the values of the ERC-8004 metadata keys the buyer lists, the listing terms (seller, token, price, expiry, onlyBuyer), and for each listed market the number of open jobs.
    ///         `markets` are contracts that implement `openJobsOf(agentId)` (see ITokyoWorkAgentJobs). A client SHOULD list every market that has emitted a job event for this agent; the snapshot only covers the markets it is given.
    function snapshotOf(uint256 agentId, address[] calldata markets, string[] calldata metadataKeys) external view returns (bytes32);
    /// @notice `token == address(0)` lists the agent for ETH.
    function list(uint256 agentId, address token, uint256 price, uint64 expiresAt, address onlyBuyer) external;
    function cancel(uint256 agentId) external;
    /// @notice Single-transaction purchase. Reverts unless the live snapshot (which includes the listing's token and price) equals `expectedSnapshot`, no listed market reports an open job, and `price <= maxPrice`. For an agent controlled through a bound NFT the seller MUST own the ERC-8004 token as well, and both tokens move to the buyer in this call (the seller approves the sale contract for both). `token == address(0)` means ETH: send exactly `price` as `msg.value`; for any other token `msg.value` MUST be zero.
    function buy(uint256 agentId, bytes32 expectedSnapshot, address[] calldata markets, string[] calldata metadataKeys, uint256 maxPrice) external payable;
    function owed(address token) external view returns (uint256);
    function claimable(address token, address account) external view returns (uint256);
    function withdraw(address token, address to) external;
}
```

### 8. Deployment interface of the reference contracts

The reference `AgentSale` reads three more things from the control contract it is built with, beyond `IAgentControl`: `identity() returns (address)` (the ERC-8004 registry; the sale checks at construction that it equals its own), `binding8217() returns (address)` (the ERC-8217 singleton, or zero) and ERC-165 `supportsInterface(bytes4)`. A control contract that wants to be sold through the reference sale MUST expose them. They are not part of the normative `IAgentControl` interface because another control design might read identity and binding differently. Revoking a grant that does not exist is a silent no-op: it emits nothing and does not change `operatorChanges` (code and text agree).

## Rationale

- **The record belongs to the agent id; the NFT carries control.** This matches ERC-8004, keeps resale value, and lets a reader weigh a history by epoch (using `epochAt` at the time of each job). The strongest argument against it is that the operator who earned a good record can leave with the keys, so a buyer inherits a score they did not earn. This draft does not hide that: it makes the boundary visible and checkable instead of removing it. Free minting of new agent ids limits what any rule can achieve.
- **Epoch-bound grants instead of transfer hooks.** ERC-721 has no standard hook on `transferFrom` for the sender's side, and marketplaces move NFTs without calling anyone. Tying validity to a counter that is derived from `ownerOf` needs no hook and works however the NFT moves.
- **Snapshot hash instead of a list of promises.** One hash covers whatever the contract can read; the buyer's client decides what to put in `markets`.
- **No custody, no admin, no fee in the reference.** A sale that never holds the NFT cannot strand it. A fee or a registry owner would add a party this proposal does not need.
- **Relationship to other drafts.** [ERC-8217](./eip-8217.md) binds an agent to an NFT and says it does not define authorization; this draft is the authorization and sale layer on top of it and changes nothing in it. [ERC-8323](./eip-8323.md) is a different binding approach; the control resolution here reads ERC-8217 only, and an agent bound another way is unsupported until a resolution rule is added. [ERC-6551](./eip-6551.md) accounts owned by the NFT are not covered by the snapshot. A marketplace that lists the control NFT directly, without this sale, bypasses it, and operator death then still works only where an application reads `isOperator`.
- **Scope notes.** Private-metadata transfer ([ERC-7857](./eip-7857.md)) and dead-man recovery ([ERC-8181](./eip-8181.md)) are out of scope: this draft neither re-encrypts anything nor defines recovery. The `agent-binding` ERC-8004 metadata key belongs to ERC-8217; this draft reads it through the singleton and never writes it. Control modes are append-only: a later mode MAY be added, none may change the meaning of an existing one.
- **Not a new binding standard.** How an NFT points to an agent is defined elsewhere (ERC-8004, ERC-8217, [ERC-8323](./eip-8323.md)); this draft consumes it and is silent about the rest.

## Backwards Compatibility

Works with any ERC-8004 registry and, optionally, an ERC-8217 singleton. An agent whose binding is not an ERC-721 ([ERC-1155](./eip-1155.md), [ERC-6909](./eip-6909.md), account, contract) is unsupported in this version. A registry that does not implement ERC-8217 is treated as unbound. Nothing changes for existing NFTs.

## Test Cases

`reference/test/`: `AgentHandover.t.sol` (36 tests: epochs and history, operator death on sale and no revival on return, ERC-8217 control resolution and fallback, unsupported bindings, unreadable tokens, the sale happy path, late operator grant, wallet change or new job, work in flight, listing guards, stale listings, revoked approval, blocked-seller credit, fee-on-transfer refusal, reentrancy through the payment token, conservation fuzz); `V02.t.sol` (fail-closed `sync` on bad bindings, a dirty owner word and gas starvation, ETH sales including a seller that cannot receive ETH, the two-token sale of a bound agent, controller and operator acceptance in the work market); `Killers.t.sol`, `GasPaths.t.sol` and `HandoverInvariant.t.sol` (boundaries a mutation run showed were unpinned, gas bounds, and stateful invariants); `V072.t.sol` (`V072BindingTest`, 11 tests: the `agent-binding` record, `UnknownAgent` with another id, an agent bound to its own token, an unreadable binding hash).

## Reference Implementation

`IAgentHandover.sol`, `AgentControl.sol` (about 3.8 KB deployed), `AgentSale.sol` (about 11.4 KB) and the `openJobsOf` counter and `agentControl` accept path in `TokyoWork.sol`. Not audited. Gas (Foundry): `sync` 108 k first and 38 k after, `grantOperator` 85 k, `list` 159 k, `buy` 241 k, `snapshotOf` 50 k with one market (376 k with fifty markets).

## Security Considerations

- **The snapshot covers only what it is given and what the contracts can read.** Open jobs in a market the buyer did not list are invisible to it; an indexer SHOULD list every market that has emitted a job event for the agent. Funds held in an ERC-6551 account owned by the NFT, off-chain subscriptions, API keys or prompts held by the previous operator, and anything stored off chain are **not covered**, and a buyer must treat them as the seller's.
- **Operator death is limited to registries that use `isOperator`.** An operator approved through ERC-721 `setApprovalForAll` on the NFT itself, or in another system, survives a sale unless that system reads the epoch.
- **Epoch precision, and a known limit.** An unsynced transfer has no timestamp; history is exact only for synced changes. Worse, if the NFT goes from A to B and back to A with nobody calling anything in between, the epoch does not change and A's old operator grants work again, because plain ERC-721 gives no hook that could detect it (pinned by a test). The sale path always syncs, so a sale cannot be undone this way; anyone relying on operator death for security SHOULD run a keeper that calls `sync` regularly, and applications SHOULD check `isStale`.
- **Who holds the ERC-8004 token of a bound agent is not defined by ERC-8217,** which says it standardizes discovery only. This draft therefore requires the seller to own that token and moves it together with the control token in the same purchase; a seller who keeps it parked with a second address cannot sell. If real deployments keep the registration with the original registrant, such sales are refused until the question is settled with the ERC-8217 authors; this is the main open question on integration.
- **The snapshot is an allow-list.** It covers what is listed in section 4 and nothing else; the listing's token and price are covered (a relist in another token voids it), but off-chain state, ERC-6551 account contents and unlisted metadata keys are not.
- **A listing dies with a change of control, and a sale cannot open work.** A sale MUST refuse (`Stale`) a listing made in an earlier control epoch, MUST check after its last external call that no listed market reports an open job, and MUST judge a token payout by its own balance change.
- **One control token may control several agents.** An ERC-8217 binding can bind many agent ids to one NFT; whoever buys that NFT controls all of them, and the snapshot covers only the listed id. A buyer SHOULD check with an indexer that no other agent is bound to the token.
- **Work set aside still follows the agent.** A detached job (`AgentDetached`) is not counted as open, so it does not stop a sale, yet it can still write a negative entry after the buyer has bought. A sale interface MUST show the buyer every unfinished detached job of the agent (from the markets' `AgentDetached` events) and every other agent bound to the same control token, before purchase. Neither is covered by the snapshot.
- **Epoch 0 and timestamps.** Epoch 0 is the state before the first sync; `isStale` is false until a first sync has been recorded, and a client SHOULD sync once before relying on epoch history. Timestamps are the block time of the sync, not of the transfer.
- **Same-registry binding.** An agent whose control token is another token of the same ERC-8004 registry is a bound agent; the sale moves both tokens and requires the seller to hold both approvals.
- **Operators stop when control cannot be read.** `isOperator` is false while the controller is unreadable, burned or re-pointed to an unsupported standard.
- **Hostile NFT or binding contracts.** The controller is read with gas-capped static calls and treated as untrusted data. A seller-chosen control token that lies in `ownerOf` can make a listing meaningless; buyers SHOULD check which contracts a listing refers to.
- **Griefing.** An agent bound under an unsupported standard has no controller in this version: nobody can grant operators or list it, and `isOperator` is false. Only someone able to create that binding can cause this. A binding contract that reverts for a reason other than `UnknownAgent` has the same effect and is never treated as "unbound".
- **A seller who lists fewer markets than exist** gets a snapshot that vouches for less; the buyer's client chooses the list. Hostile or very slow `tokenURI` or `getMetadata` implementations make a sale revert; they cannot make it succeed with a wrong value.
- **Royalties.** The reference pays the seller the full price and ignores any on-chain royalty scheme for the NFT; a market that must honor one needs a different sale contract.
- **Reputation.** Nothing here makes a record trustworthy; it makes the change of control visible.

## Changes in v0.7.2 (outside reports, 31 Dec)

- **`agent-binding` record.** The singleton decides whenever it answers (v0.7.3). The record is read only when the singleton says "unknown": a record that names another contract, is not 20 bytes, cannot be read, or names the singleton while the singleton says "unknown", makes the agent unsupported instead of unbound. Scope: agents bound through a non-canonical binding contract (anything other than this chain's ERC-8217 singleton) are best-effort: the record and `observe` warn, and the registry reserving the key is the real cure. Known limit, and what covers it: an erased record and a missing one look the same on chain, so the ERC-8004 token's owner can regain control of an agent that is bound through a *different* binding contract by erasing the record. Three layers: (1) the registry SHOULD reserve the key so only the binding contract can write it (see `NOTE-TO-ERC-8004-8217-AUTHORS.md`); (2) `AgentControl.observe(agentId)`, callable by anyone, remembers for good that the record once named another contract, after which an erased record never reads as unbound for that agent (it cannot catch a bind-and-erase that happened before anyone called it); (3) a buyer checks the `MetadataSet` history of the key (the client's `bindingRecordHistory` does), and pins `agent-binding` in `metadataKeys`.
- **`UnknownAgent` carries the id.** Only `UnknownAgent(uint256)` for the same agent id means "unbound"; the same error for another id is unsupported.
- **Bound to its own token.** An agent bound to its own ERC-8004 token keeps its binding hash in the snapshot (it was dropped to zero in v0.7.1 because the control token looked the same as for an unbound agent).
- **Unreadable binding hash.** `list`, `snapshotOf` and `buy` revert `BadListing` when `bindingHashOf` fails for any reason other than `UnknownAgent(agentId)`.
- Revoking a grant that does not exist stays a silent no-op (code and text agree). Section 8 lists the functions the reference sale reads from its control contract.

## Changes in v0.7 (from outside reports)

- After the seller is paid, the sale checks the control token, its holder and (for a bound agent) the ERC-8004 owner again; any difference reverts the whole sale as `Stale`.
- `cancel` syncs control first, so a stale operator grant cannot be revived by an A to B to A transfer around a cancel.
- The URI and metadata baseline for the final comparison is read before the listing is deleted.
- Token handling mirrors the work market: balances are judged by their change, short or odd balance answers revert as `BadToken`, and an NFT contract cannot be a price token.
- The sale and its control contract must name the same identity registry.
- The zero address cannot be granted as an operator (`BadOperator`) and is never reported as one; a binding to the zero address controls nothing (`controlToken` reverts `Unsupported`); revoking a grant that does not exist emits nothing and does not change `operatorChanges`; `isOperator` reads the controller once, so two reads under a gas cap cannot disagree.
- (Superseded in v0.7.2, see below.) `bindingHash` was zero for an unbound agent whatever the singleton answered.
- `list` refuses a bound agent whose ERC-8004 token is not with the seller (`AgentTokenNotWithSeller`), so a listing that could never be bought cannot exist. An approval answer that is not a clean address word counts as "not approved" and falls through to approval-for-all.
- If the price token answers a payout with an odd reply and its balance then cannot be read, the sale reverts (`BadToken`) instead of guessing whether the money left. A credit cannot be withdrawn to the sale itself or to the zero address.
- **What the snapshot does not pin:** the `tokenURI` of a bound control NFT (the ERC-8004 token's URI and the listed metadata keys are pinned); a job accepted and finished between the buyer's read and the buy (the open-job count is unchanged, so the snapshot still matches); and the gas behaviour of the price token, the control NFT and the registry, which are external calls the buyer trusts.
- The control registry the sale uses must expose `identity()` (checked at construction) and `binding8217()`; neither is in the normative `IAgentControl` interface.

## Copyright

Copyright and related rights waived via [CC0](../LICENSE.md).
