# Review notes: limits and open questions (v0.6, 26 Dec 2026)

A map for reviewers. Each item says what is true, how we know, and where to push. Start with the first section.

## Checked against real contracts (new in v0.5)
- **ERC-8004 reputation gas.** A fork test (`reference/test/ForkErc8004.t.sol`, run on Base against the registries at the addresses listed in the ERC-8004 contracts repo) found that the first feedback from a new client costs about 192 000 gas. v0.4's 150 000 cap made the write fail silently on the real registry. The cap is now 300 000 (`REPUTATION_GAS`) and the test passes on the fork with the real `giveFeedback`. The market's argument layout is accepted by the real registry.
- **Pending validation reads as response 0.** Read from the ERC-8004 reference registry source: a request that is not answered yet reports response 0, a non-zero `lastUpdate` and an empty response hash. v0.4's `ValidationArbiter` would have treated that as a "0 percent" ruling after the delay. Fixed: a result counts only when the response hash is non-zero. Test: `test_C9_a_pending_validation_request_is_never_a_ruling`. Source re-read on 25 Dec 2026 (`ValidationRegistryUpgradeable.sol`): `validationRequest` stores `lastUpdate = block.timestamp`, response 0 and an empty response hash; `getValidationStatus` does not return the registry's internal `hasResponse` flag. Consequence, failing closed: a validator that answers with an empty response hash cannot rule through this arbiter, and the job then settles by the market's lapse payout.
- **ERC-8217 bindings cannot be re-pointed.** Read from the ERC-8217 text: once `agent-binding` is written it is immutable and the interface has no setter. Only control moves with the master NFT. This narrows the `AgentSale.cancel` concern; it is still tested only against mocks.
- **Other claims re-checked on 25 Dec 2026:** the Chainlink VRF v2.5 wrapper address used in our checks is the one Chainlink's documentation lists as the VRF Wrapper for Base Mainnet, and its on-chain coordinator matches the documented coordinator; ERC-8004, ERC-8217, ERC-8469 and ERC-8183 are all still Draft on the ERC repository; the ERC-8004 registries have code on Base Sepolia and Ethereum Sepolia at the addresses in the ERC-8004 contracts repository; the "98.7 percent" figure was read in the paper itself (arXiv PDF, Figure 17 and Table 12), not through a summary. ERC-8217 binding immutability is stated in its text ("Bindings are immutable").

## Jury arbiter: what to attack
- **Randomness is not "verifiable" here.** `JuryArbiter` checks WHO delivered the random word (an immutable source address) and verifies no proof. `ChainlinkVrfSource` forwards a word from a Chainlink VRF v2.5 wrapper and also verifies no proof: the proof is checked by Chainlink before it calls the wrapper, so the draw is only as verifiable as Chainlink's VRF, and only if the deployer points the source at the real wrapper. The block-hash fallback is weaker (a block producer can influence it) and is flagged `weak` in events. It is allowed only if no source is set or the source has been silent for `randomTimeout`.
- **Sybil.** Panel seats are limited only by bond. One person with many bonded addresses can fill a panel. The bond size is the only brake.
- **Bribery.** Commit-reveal stops copying votes; it does not stop paying a juror. The median outcome and appeal to a larger fresh panel are the mitigation.
- **Time budget.** A case opens only if the job's remaining ruling window covers both rounds and the appeal window. Otherwise it does not open and the market's lapse payout applies.
- **Appeal rule.** The appellant's bond is refunded if the second panel's median differs from the first by more than 500 bps, otherwise it goes to the second panel.
- **Chainlink source: what was and was not checked.** Checked with a mock wrapper: payment of the quoted price, the native-payment flag and its tag, one word per request, only the jury may request, only the wrapper may call back, a failing jury cannot block the wrapper, an unfunded source degrades to the weaker draw after `randomTimeout`. Checked on a Base fork (read-only): the wrapper answers the price read and its code contains the `requestRandomWordsInNative` selector (a first draft used a wrong function name; this check caught it). NOT checked: a real request and callback (needs funds and a signing step); the callback gas on a real chain (the mock measured about 377 000 gas for a 5-seat draw; the source requires a limit of at least 1 000 000; the 7-seat appeal draw was not measured separately); that the payment flag is honoured.
- **Mutation check:** 38 injected errors in `JuryArbiter` and `ChainlinkVrfSource`, 35 killed, 3 equivalent survivors argued in `MUTATION-V05.md`. The full run was not repeated after the last two tests; the three related mutants were re-run alone.

## Open by design (carried from v0.4)
- **Zero-bond squatter.** Someone can accept an open job with no bond and never deliver. Use a bond or a short deadline.
- **Poster can reject at `rejectBps = 0`.** A worker should read `rejectBps` before accepting.
- **Reward cut by a tender under a plain `accept`.** Use `acceptAt` with the expected reward.
- **A to B to A round trip.** An unobserved transfer of the control NFT out and back revives the old operators.
- **Token behaviour.** A token that blocks the market can leave money stuck while the status is terminal.
- **Cheap reputation.** `MIN_REWARD` makes dust jobs cost more; several wallets of one person are not detected.
- **Size.** `TokyoWork` has under 1 KB of bytecode left. That is why arbitration lives in a separate contract.

## Text still open
- Header fields `eip`, `created`, `discussions-to` are placeholders until the ERC repository assigns them; we do not invent a number.
- The drafts use project names (`TokyoWork`, scope `twp.accept`). A submission would rename them.
- Interface ids to re-check after any change: core `0xa3cc1306` (unchanged in v0.5; `JuryArbiter` is a separate contract).
