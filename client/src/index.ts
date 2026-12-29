// Tokyo Work client. Builds UNSIGNED transactions and reads state. It never holds a key, never signs and never sends.
// A wallet (or the caller's own signer) takes each `UnsignedTx`, shows it to the person, signs it and sends it.
import { encodeFunctionData, encodeAbiParameters, keccak256, type Address, type Hex, type PublicClient, parseAbiParameters } from "viem";
import { tokyoWorkAbi, juryArbiterAbi } from "./abi.js";

export interface UnsignedTx { to: Address; data: Hex; value: 0n; chainId: number; description: string }

export interface Terms {
  token: Address; reward: bigint; bond: bigint; deadline: bigint; reviewWindow: number; escalateWindow: number; rulingWindow: number;
  rejectBps: number; rulingLapseBps: number; forfeitToPosterBps: number; silenceBps: number; arbiter: Address; admitter: Address; reservedFor: Address; reservedUntil: bigint;
  contentHash: Hex; parent: Hex;
}

const ERC20_APPROVE = [{ type: "function", name: "approve", stateMutability: "nonpayable", inputs: [{ name: "spender", type: "address" }, { name: "amount", type: "uint256" }], outputs: [{ type: "bool" }] }] as const;
const ZERO = "0x0000000000000000000000000000000000000000" as Address;
const ZERO32 = ("0x" + "00".repeat(32)) as Hex;
export const STATUS = ["None", "Open", "Active", "Delivered", "RejectPending", "Disputed", "Paid", "Rejected", "Refunded", "Cancelled"] as const;

export class TokyoWorkClient {
  constructor(readonly opts: { market: Address; chainId: number; arbiter?: Address; reader?: PublicClient }) {}

  private tx(to: Address, abi: any, functionName: string, args: unknown[], description: string): UnsignedTx {
    return { to, data: encodeFunctionData({ abi, functionName, args } as any), value: 0n, chainId: this.opts.chainId, description };
  }
  private m(fn: string, args: unknown[], d: string) { return this.tx(this.opts.market, tokyoWorkAbi, fn, args, d); }
  private a(fn: string, args: unknown[], d: string) {
    if (!this.opts.arbiter) throw new Error("no arbiter address configured");
    return this.tx(this.opts.arbiter, juryArbiterAbi, fn, args, d);
  }
  private get r(): PublicClient { if (!this.opts.reader) throw new Error("no reader (PublicClient) configured: reads are unavailable"); return this.opts.reader; }

  /** Terms with safe defaults: no arbiter, no admission, no reservation. The caller supplies the money terms and the content hash. */
  static terms(p: Pick<Terms, "token" | "reward" | "deadline" | "contentHash"> & Partial<Terms>): Terms {
    return { bond: 0n, reviewWindow: 86400, escalateWindow: 86400, rulingWindow: 259200, rejectBps: 0, rulingLapseBps: 0, forfeitToPosterBps: 0, silenceBps: 10000,
      arbiter: ZERO, admitter: ZERO, reservedFor: ZERO, reservedUntil: 0n, parent: ZERO32, ...p };
  }

  // ---- approvals (the market pulls reward + fee at post, and the bond at accept)
  approveToken(token: Address, spender: Address, amount: bigint): UnsignedTx {
    const ok = [this.opts.market, this.opts.arbiter].some((a) => a && a.toLowerCase() === spender.toLowerCase());
    if (!ok) throw new Error("refused: the spender must be the configured market or arbiter");
    if (amount >= 1n << 255n) throw new Error("refused: no unlimited approvals; approve the exact amount");
    return this.tx(token, ERC20_APPROVE, "approve", [spender, amount], `Allow ${spender} to move ${amount} of ${token}`);
  }

  // ---- the lifecycle
  post(t: Terms) { return this.m("post", [t], `Post a job: reward ${t.reward} of ${t.token}`); }
  accept(id: Hex, agentId = 0n) { return this.m("accept", [id, agentId], `Accept job ${id}`); }
  acceptAt(id: Hex, agentId: bigint, minReward: bigint) { return this.m("acceptAt", [id, agentId, minReward], `Accept job ${id} only if the reward is at least ${minReward}`); }
  deliver(id: Hex, deliverable: Hex) { return this.m("deliver", [id, deliverable], `Deliver work (hash ${deliverable}) for ${id}`); }
  approve(id: Hex) { return this.m("approve", [id], `Approve and pay job ${id}`); }
  reject(id: Hex, reasonHash: Hex) { return this.m("reject", [id, reasonHash], `Reject job ${id} (reason hash ${reasonHash})`); }
  dispute(id: Hex) { return this.m("dispute", [id], `Dispute the rejection of ${id}`); }
  cancel(id: Hex) { return this.m("cancel", [id], `Cancel open job ${id}`); }
  /** The exits anyone can call once their time has come. */
  claimAfterSilence(id: Hex) { return this.m("claimAfterSilence", [id], `Pay the worker: the poster stayed silent on ${id}`); }
  settleRejection(id: Hex) { return this.m("settleRejection", [id], `Settle the standing rejection of ${id}`); }
  settleLapsedRuling(id: Hex) { return this.m("settleLapsedRuling", [id], `Settle ${id}: the arbiter did not rule in time`); }
  expire(id: Hex) { return this.m("expire", [id], `Expire ${id}: never delivered by the deadline`); }
  withdraw(token: Address, to: Address) { return this.m("withdraw", [token, to], `Withdraw credit in ${token} to ${to}`); }

  // ---- jury arbiter (separate contract)
  bond(amount: bigint) { return this.a("bond", [amount], `Bond ${amount} to be a juror`); }
  openCase(id: Hex) { return this.a("openCase", [id], `Open an arbitration case for ${id}`); }
  startDraw(id: Hex) { return this.a("startDraw", [id], `Ask the random source to draw the panel for ${id}`); }
  startWeakDraw(id: Hex) { return this.a("startWeakDraw", [id], `WEAKER fallback: start a block-hash draw for ${id}`); }
  pinWeakDraw(id: Hex) { return this.a("pinWeakDraw", [id], `WEAKER fallback: finish the block-hash draw for ${id}`); }
  commit(id: Hex, commitment: Hex) { return this.a("commit", [id, commitment], `Commit a hidden vote on ${id}`); }
  reveal(id: Hex, workerBps: number, salt: Hex) { return this.a("reveal", [id, workerBps, salt], `Reveal the vote ${workerBps} bps on ${id}`); }
  settleRound(id: Hex) { return this.a("settleRound", [id], `Settle the voting round for ${id}`); }
  appeal(id: Hex) { return this.a("appeal", [id], `Appeal the panel's result on ${id} (costs the appeal bond)`); }
  finalize(id: Hex) { return this.a("finalize", [id], `Apply the final ruling to ${id}`); }

  /** The hash a juror commits to. Matches JuryArbiter.commitmentOf byte for byte (tested). Keep the salt secret until reveal. */
  commitmentOf(id: Hex, round: number, juror: Address, workerBps: number, salt: Hex): Hex {
    if (!this.opts.arbiter) throw new Error("no arbiter address configured");
    const tag = keccak256(new TextEncoder().encode("TokyoJury.vote.v1") as any);
    return keccak256(encodeAbiParameters(parseAbiParameters("bytes32, address, bytes32, uint8, address, uint16, bytes32"), [tag, this.opts.arbiter, id, round, juror, workerBps, salt]));
  }

  // ---- reads (need a reader)
  async nextId(poster: Address): Promise<Hex> { return (await this.r.readContract({ address: this.opts.market, abi: tokyoWorkAbi, functionName: "nextId", args: [poster] })) as Hex; }
  async statusOf(id: Hex): Promise<(typeof STATUS)[number]> { const s = (await this.r.readContract({ address: this.opts.market, abi: tokyoWorkAbi, functionName: "statusOf", args: [id] })) as number; return STATUS[s]!; }
  async getJob(id: Hex) { return this.r.readContract({ address: this.opts.market, abi: tokyoWorkAbi, functionName: "getJob", args: [id] }); }
  async nextTimeout(id: Hex) { const [at, selector] = (await this.r.readContract({ address: this.opts.market, abi: tokyoWorkAbi, functionName: "nextTimeout", args: [id] })) as [bigint, Hex]; return { at, selector }; }
  async claimable(token: Address, who: Address) { return (await this.r.readContract({ address: this.opts.market, abi: tokyoWorkAbi, functionName: "claimable", args: [token, who] })) as bigint; }
  async workerBpsOf(id: Hex) { return Number(await this.r.readContract({ address: this.opts.market, abi: tokyoWorkAbi, functionName: "workerBpsOf", args: [id] })); }
}
