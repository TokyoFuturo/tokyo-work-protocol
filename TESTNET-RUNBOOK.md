# Test network runbook and record (v0.7, 28 Dec 2026)

How to deploy the reference contracts to a test network, and the record of the Robinhood Chain testnet deployment and tests of 28 Dec 2026. Do not use a mainnet. The script `reference/script/DeployTestnet.s.sol` runs only on an allowlist of known test networks (chain ids 31337, 11155111, 84532, 421614, 11155420, 97, 80002 and 46630, the Robinhood Chain testnet) and refuses every other chain, mainnets included. It stops before deploying if any address you give has no code, if `FEE_BPS` is above 1000, or if the bond token has no readable `decimals()`; jury amounts are scaled by those decimals. Its logic is covered by `test/DeployScript.t.sol`.


## 1. Prepare
1. A test wallet funded with test ETH from a faucet, never a wallet that holds real funds. Use `cast wallet import <name> --interactive` (it asks for the key at the prompt; nothing goes in a file or in shell history) and `--account <name>` when deploying.
2. A test ERC-20 to use as the bond token (and to pay jobs in): any mintable token or a faucet token. Put its address in `BOND_TOKEN`. If your test network has no such token, deploy one first (any plain OpenZeppelin-style ERC-20 with a public `mint`, or the `MockToken` in `reference/test/Mocks.sol`), mint a few thousand units to each test wallet, and check its `decimals()` before you set rewards: the reference minimum reward is in the token's smallest unit.
3. Optional randomness: set `VRF_WRAPPER` to a Chainlink VRF v2.5 wrapper address that exists on your test network (look it up in Chainlink's docs and check it with the read-only fork check below). The script then deploys `ChainlinkVrfSource` and names it as the jury's source; the source needs native token to pay for each draw. Leave it unset to use the weak fallback only.
4. Optional: `IDENTITY` and `REPUTATION` (ERC-8004 registries), `VALIDATION`, `AGENT_CONTROL`, `FEE_BPS`. Check that the registries have code on your network before you pass them: `cast code <address> --rpc-url $RPC | head -c 20`. The ERC-8004 repository lists the same registry addresses on several test networks.

## 2. Dry run (no signing, no network writes)
```bash
cd reference
export RPC=<test network rpc>; export BOND_TOKEN=<token>; export SINK=<address>
forge script script/DeployTestnet.s.sol --rpc-url $RPC --sender <deployer address>
```
The log prints the contract addresses it would create.

## 3. Deploy and verify
```bash
forge script script/DeployTestnet.s.sol --rpc-url $RPC --account <name> --broadcast --verify --etherscan-api-key $KEY
```
Record the addresses and the transaction hashes. Compiler 0.8.28, via-IR on, optimizer 200 runs, EVM cancun (see `foundry.toml`). Give every send some gas headroom (for example `--gas-estimate-multiplier 300`) and check the receipt for success: on the Robinhood testnet a bare estimate was occasionally a little low and the transaction was mined as failed.

## 4. Smoke tests
Use `client/` to build unsigned transactions: approve, post, accept, deliver, approve; then a rejection and a dispute with the jury arbiter: three bonded juror wallets, `openCase`, the weak draw (or `startDraw` with a source), commit, reveal, `settleRound`, `finalize`. The jury windows in `DeployTestnet.s.sol` are one hour each; `script/DeployTestJury.s.sol` deploys the same `JuryArbiter` code with 10-minute windows and small stakes so a whole case runs in about 35 minutes (test setting, not a recommendation).

## 5. Fork test of the real registries (read-only, no keys)
```bash
FORK_URL=https://mainnet.base.org forge test --match-contract ForkErc8004 -vv
```
Passed on 25 and 28 Dec 2026 against Base mainnet state in a local fork (no transaction sent). It needs the registries at the addresses in the ERC-8004 repository and is skipped when `FORK_URL` is unset.

## 6. Read-only check of a Chainlink wrapper (no keys)
```bash
FORK_URL=<rpc> VRF_WRAPPER=<wrapper address> forge test --match-contract ForkChainlinkWrapper -vv
```
Ran on 25 Dec 2026 against Base with a wrapper address taken from a public ABI listing; it passed (price read answers, selector present). It does not send a request.

## Record: Robinhood Chain testnet (chain 46630), 29 Dec 2026
Deployed from `0xff754637eAce4ec8Db7F3b825BdAB2Dd90F0b1F9` with `script/DeployTestnet.s.sol`, at a cost of about 0.00025 test ETH. This is the build with the `silenceBps` term (an earlier build was deployed on 28 Dec and replaced by this one).
- TokyoWork (v0.7): `0x826157177CE763BddE108805C9AC931211C2ba8F` (23,218 bytes; tx `0x0af5ee66cc104229b934b796db9f8946f76f8cffb0b5d711753c9a19a0e261cd`). `supportsInterface(0xac33d4f2)` reads true and `MIN_SILENCE_BPS()` reads 5000.
- JuryArbiter: `0xA899c61CFE55127724f17BB47C4DdAACa9fe7c3A` (21,094 bytes; tx `0x72af7e0c080017664f8423de84f7b47bedf92afa43aacb69735c598fe0dc497f`).
- Settings: sink `0x…dEaD`, fee 0, no VRF source (weak fallback only), ERC-8004 registries on the same chain (identity `0x8004A818BFB912233c491871b3d84c89A494BD9e`, reputation `0x8004B663056A597Dffe9eCcC1965A193B7388713`). The jury of this deployment is bonded in a test token that cannot be minted freely, so the dispute test below uses a second JuryArbiter.

**Smoke test** (paid in the chain's test USDG, `0x1eC185467cA2D5d1c24f0EdCB91301Bca4d0a787`, 6 decimals; poster `0xff75…b1F9`, worker a throwaway wallet `0xaDB0A1973df44F45D6eA74aeCA355Db268fDBCe7`):
- Approve: post → accept → deliver → approve. Status Open, Active, Delivered, Paid. The worker received the full reward by direct push (no credit left to withdraw).
- Reject: `rejectBps` 20%, post → accept → deliver → reject → `settleRejection`. Status RejectPending, then Rejected, the worker keeping 20% and the poster 80%.
- Cancel: post → cancel. Status Cancelled, poster refunded.

**Jury dispute** (second JuryArbiter `0xf5E184A18da6feF2510c207340adFaff5BB7c9A2`, same contract code, stake and fees in test USDG, 10-minute windows, three bonded jurors, no random source so the weak draw):
- 3 USDG job with a 0.5 USDG worker bond, rejection by the poster, dispute by the worker, `openCase` (poster pays the 1 USDG case fee), weak draw, three jurors drawn, commit, reveal, `settleRound`, `finalize` after the appeal window. Final job status Rejected, which is correct for a split ruling (Paid means the whole reward went to the worker). Each juror received a credit of 0.333333 (the case fee split three ways).
- Not run on the testnet: the appeal round (needs five more jurors in the pool); it is covered by the local tests.

**Silence with a partial share** (same deployment, run in parallel with the dispute above): a 2 USDG job posted with `silenceBps` 6000, delivered and left unanswered by the poster for the one-hour review window, was settled by `claimAfterSilence`. Status Rejected with outcome Silence: the worker received 1.2 USDG (60%) plus the bond, the poster 0.8 USDG back.

**Expiry** (same run): a 2 USDG job nobody accepted before its deadline was refunded to the poster by `expire` (status Refunded).

After all runs the escrow held 0 test USDG: worker 11.6 USDG and poster 14.4 USDG of their balances at the end of the run, jurors 1.0 in credits, nothing stuck.
