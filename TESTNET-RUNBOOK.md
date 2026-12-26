# Test network runbook (WRITTEN, NOT RUN) — v0.5, 25 Dec 2026

Nothing in this file has been executed. Every step that signs, funds or deploys is for the owner. Do not use a mainnet. The script `reference/script/DeployTestnet.s.sol` refuses chain ids 1, 10, 56, 8453, 42161 and 4663 (compiled, not simulated).

## 0. Choose the network (owner)
The ERC-8004 contracts repo lists the same registry addresses on several test networks (Sepolia and Base Sepolia among them; checked in its README on 25 Dec 2026, not on chain). Base Sepolia or Sepolia is the suggested target because the real registries exist there. Confirm the code is present first (read-only):

```bash
cast code 0x8004A818BFB912233c491871b3d84c89A494BD9e --rpc-url $RPC | head -c 20
cast code 0x8004B663056A597Dffe9eCcC1965A193B7388713 --rpc-url $RPC | head -c 20
```
These are the Sepolia-class IdentityRegistry and ReputationRegistry addresses from the ERC-8004 repo. On 25 Dec 2026 both had deployed code (130 bytes, a proxy) on Base Sepolia and on Ethereum Sepolia (read with `cast codesize`). If `cast code` prints `0x` on your network, deploy without registries (leave `IDENTITY` and `REPUTATION` unset).

## 1. Prepare (owner)
1. A fresh test wallet funded with test ETH from a faucet. Never the paying wallet. Use `cast wallet import tw-test --interactive` (it asks for the key at the prompt; nothing goes in a file or in shell history).
2. A test ERC-20: deploy any mintable token, or use a faucet token. Put its address in `BOND_TOKEN`.
3. Optional randomness: set `VRF_WRAPPER` to a Chainlink VRF v2.5 wrapper address that exists on your test network (look it up in Chainlink's docs for that network and check it with the read-only fork check below). The script then deploys `ChainlinkVrfSource` and names it as the jury's source. Afterwards the source needs native token to pay for each draw (send some to its address; the owner decides how much). Unset `VRF_WRAPPER` to use the weak fallback only, which is fine for a first test. `RANDOM_SOURCE` can name any other source contract instead.

## 2. Dry run (no signing, no network writes)
```bash
cd reference
export RPC=<test network rpc>; export BOND_TOKEN=<token>; export SINK=<address>
forge script script/DeployTestnet.s.sol --rpc-url $RPC
```
Read the log. It prints the three contract addresses it would create.

## 3. Deploy and verify (owner signs)
```bash
forge script script/DeployTestnet.s.sol --rpc-url $RPC --account tw-test --broadcast --verify --etherscan-api-key $KEY
```
Record the addresses and the transaction hashes. The compiler is 0.8.28, optimizer 200 runs, EVM cancun (see `foundry.toml`).

## 4. Smoke tests with the client (owner signs through their wallet)
Use `client/` to build unsigned transactions: approve, post, accept, deliver, approve. Then a rejection and dispute with the jury arbiter: three bonded juror wallets, `openCase`, `startDraw` (or the weak draw after the timeout), commit, reveal, `settleRound`, `finalize`. Expected status values are in `client/test/client.test.ts`.

## 5. Fork test of the real registries (read-only, no keys)
```bash
FORK_URL=https://mainnet.base.org forge test --match-contract ForkErc8004 -vv
```
This ran once on 25 Dec 2026 against Base mainnet state in a local fork (no transaction sent) and passed. It needs the registries to exist at the addresses in the ERC-8004 repo; it is skipped when `FORK_URL` is unset. It cannot test ERC-8217 binding behaviour: no ERC-8217 singleton address was found in its draft text.

## 6. Read-only check of a Chainlink wrapper (no keys)
```bash
FORK_URL=<rpc> VRF_WRAPPER=<wrapper address> forge test --match-contract ForkChainlinkWrapper -vv
```
Ran on 25 Dec 2026 against Base with a wrapper address taken from a public ABI listing; it passed (price read answers, selector present). It does not send a request.

## What the owner decides
Network, token, who the sink is, whether to run steps 3 and 4, and whether to publish the resulting addresses.
