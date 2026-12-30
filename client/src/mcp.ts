// MCP tool definitions for the Tokyo Work client. Every write tool RETURNS an unsigned transaction {to, data, value, chainId, description}.
// Nothing here signs or sends. The agent hands the transaction to a wallet that the person controls.
import { TokyoWorkClient, type Terms } from "./index.js";
import type { Address } from "viem";

const addr = { type: "string", pattern: "^0x[0-9a-fA-F]{40}$" };
const b32 = { type: "string", pattern: "^0x[0-9a-fA-F]{64}$" };
const uint = { type: "string", pattern: "^[0-9]+$", description: "decimal integer, as a string" };

export interface Tool { name: string; description: string; inputSchema: Record<string, unknown>; handler: (c: TokyoWorkClient, a: any) => Promise<unknown> | unknown }
const idOnly = { type: "object", required: ["id"], properties: { id: b32 }, additionalProperties: false };
const ser = (v: unknown): unknown => JSON.parse(JSON.stringify(v, (_k, x) => (typeof x === "bigint" ? x.toString() : x)));

export const tools: Tool[] = [
  { name: "twp_approve_token", description: "UNSIGNED tx: ERC-20 approve so the configured market or arbiter can pull the amount you give. Any other spender is refused, and so is any amount of 2^128 or more. It does NOT check that the amount matches a particular job: compare it with the job's reward, fee and bond yourself.", inputSchema: { type: "object", required: ["token", "spender", "amount"], properties: { token: addr, spender: addr, amount: uint }, additionalProperties: false }, handler: (c, a) => c.approveToken(a.token, a.spender, BigInt(a.amount)) },
  { name: "twp_post", description: "UNSIGNED tx: post a job and escrow its reward. Windows are in seconds. The returned description lists every field of the terms (including arbiter, admitter and reservedFor): check it against what the person asked for before signing.", inputSchema: { type: "object", required: ["token", "reward", "deadline", "contentHash"], properties: { token: addr, reward: uint, bond: uint, deadline: uint, reviewWindow: { type: "integer" }, escalateWindow: { type: "integer" }, rulingWindow: { type: "integer" }, rejectBps: { type: "integer" }, rulingLapseBps: { type: "integer" }, forfeitToPosterBps: { type: "integer" }, silenceBps: { type: "integer" }, arbiter: addr, admitter: addr, reservedFor: addr, reservedUntil: uint, contentHash: b32 }, additionalProperties: false },
    handler: (c, a) => { const t: Partial<Terms> = {}; for (const k of ["bond", "deadline", "reward", "reservedUntil"]) if (a[k] !== undefined) (t as any)[k] = BigInt(a[k]); for (const k of ["reviewWindow", "escalateWindow", "rulingWindow", "rejectBps", "rulingLapseBps", "forfeitToPosterBps", "silenceBps"]) if (a[k] !== undefined) (t as any)[k] = a[k]; for (const k of ["token", "arbiter", "admitter", "reservedFor", "contentHash"]) if (a[k] !== undefined) (t as any)[k] = a[k];
      return c.post(TokyoWorkClient.terms(t as any)); } },
  { name: "twp_accept", description: "UNSIGNED tx: accept an open job (locks the bond). agentId 0 if you have no ERC-8004 id. With a reader the live job is read and described; maxBond and expectedTermsHash (keccak256(abi.encode(terms))) are then enforced and need a reader.", inputSchema: { type: "object", required: ["id"], properties: { id: b32, agentId: uint, minReward: uint, maxBond: uint, expectedTermsHash: b32 }, additionalProperties: false },
    handler: (c, a) => { const agentId = BigInt(a.agentId ?? "0");
      if (c.opts.reader) return c.acceptDescribed(a.id, agentId, { minReward: a.minReward !== undefined ? BigInt(a.minReward) : undefined, maxBond: a.maxBond !== undefined ? BigInt(a.maxBond) : undefined, expectedTermsHash: a.expectedTermsHash });
      if (a.maxBond !== undefined || a.expectedTermsHash !== undefined) throw new Error("maxBond and expectedTermsHash can only be enforced with a reader (PublicClient) configured");
      return a.minReward !== undefined ? c.acceptAt(a.id, agentId, BigInt(a.minReward)) : c.accept(a.id, agentId); } },
  { name: "twp_accept_with_admission", description: "UNSIGNED tx: accept a job whose terms name an admitter, with the admitter's signed voucher (EIP-712 Accept, see admissionTypedData).", inputSchema: { type: "object", required: ["id", "voucherDeadline", "signature"], properties: { id: b32, agentId: uint, voucherDeadline: uint, signature: { type: "string", pattern: "^0x([0-9a-fA-F]{2})+$" } }, additionalProperties: false }, handler: (c, a) => c.acceptWithAdmission(a.id, BigInt(a.agentId ?? "0"), BigInt(a.voucherDeadline), a.signature) },
  { name: "twp_deliver", description: "UNSIGNED tx: commit the hash of your delivered work.", inputSchema: { type: "object", required: ["id", "deliverable"], properties: { id: b32, deliverable: b32 }, additionalProperties: false }, handler: (c, a) => c.deliver(a.id, a.deliverable) },
  { name: "twp_approve", description: "UNSIGNED tx: the poster approves and pays. With a reader the live job is read and described.", inputSchema: idOnly, handler: (c, a) => c.opts.reader ? c.approveDescribed(a.id) : c.approve(a.id) },
  { name: "twp_reject", description: "UNSIGNED tx: the poster rejects with a reason hash (must not be zero).", inputSchema: { type: "object", required: ["id", "reasonHash"], properties: { id: b32, reasonHash: b32 }, additionalProperties: false }, handler: (c, a) => c.reject(a.id, a.reasonHash) },
  { name: "twp_dispute", description: "UNSIGNED tx: the worker disputes a rejection (needs an arbiter on the job).", inputSchema: idOnly, handler: (c, a) => c.dispute(a.id) },
  { name: "twp_settle", description: "UNSIGNED tx: call the exit that is due for this job (reads nextTimeout; needs a reader). Anyone may send it.", inputSchema: idOnly,
    handler: async (c, a) => { const { at, selector } = await c.nextTimeout(a.id);
      const map: Record<string, string> = Object.fromEntries(["claimAfterSilence", "settleRejection", "settleLapsedRuling", "expire"].map((n) => [selectorOf(n), n]));
      const fn = map[selector]; if (!fn) return { due: false, at: at.toString(), selector };
      const now = c.opts.reader ? (await c.opts.reader.getBlock()).timestamp : BigInt(Math.floor(Date.now() / 1000));
      if (at > now) return { due: false, at: at.toString(), selector };
      return { due: true, at: at.toString(), tx: (c as any)[fn](a.id) }; } },
  { name: "twp_withdraw", description: "UNSIGNED tx: withdraw a credit the token blocked earlier.", inputSchema: { type: "object", required: ["token", "to"], properties: { token: addr, to: addr }, additionalProperties: false }, handler: (c, a) => c.withdraw(a.token, a.to) },
  { name: "twp_read_job", description: "READ: status, terms and parties of a job.", inputSchema: idOnly, handler: async (c, a) => ser({ status: await c.statusOf(a.id), job: await c.getJob(a.id), next: await c.nextTimeout(a.id), workerBps: await c.workerBpsOf(a.id) }) },
  { name: "twp_read_claimable", description: "READ: credit waiting for an account in a token.", inputSchema: { type: "object", required: ["token", "account"], properties: { token: addr, account: addr }, additionalProperties: false }, handler: async (c, a) => ser({ claimable: await c.claimable(a.token, a.account) }) },
  { name: "twp_jury_commitment", description: "LOCAL: compute the commitment hash for a juror vote (keep the salt secret until reveal). No transaction.", inputSchema: { type: "object", required: ["id", "round", "juror", "workerBps", "salt"], properties: { id: b32, round: { type: "integer" }, juror: addr, workerBps: { type: "integer" }, salt: b32 }, additionalProperties: false }, handler: (c, a) => ({ commitment: c.commitmentOf(a.id, a.round, a.juror, a.workerBps, a.salt) }) },
  { name: "twp_jury_commit", description: "UNSIGNED tx: commit a hidden vote.", inputSchema: { type: "object", required: ["id", "commitment"], properties: { id: b32, commitment: b32 }, additionalProperties: false }, handler: (c, a) => c.commit(a.id, a.commitment) },
  { name: "twp_jury_reveal", description: "UNSIGNED tx: reveal a vote after the commit window closes.", inputSchema: { type: "object", required: ["id", "workerBps", "salt"], properties: { id: b32, workerBps: { type: "integer" }, salt: b32 }, additionalProperties: false }, handler: (c, a) => c.reveal(a.id, a.workerBps, a.salt) },
  { name: "twp_jury_open", description: "UNSIGNED tx: open an arbitration case for a disputed job (pays the case fee).", inputSchema: idOnly, handler: (c, a) => c.openCase(a.id) },
  { name: "twp_jury_appeal", description: "UNSIGNED tx: appeal the first panel's result to a fresh panel.", inputSchema: idOnly, handler: (c, a) => c.appeal(a.id) },
];

import { toFunctionSelector } from "viem";
function selectorOf(name: string): string { return toFunctionSelector(`${name}(bytes32)`).toLowerCase(); }

/** Dispatch an MCP `tools/call` by name. Throws on an unknown tool or a bad argument shape. */
export async function callTool(client: TokyoWorkClient, name: string, args: unknown) {
  const t = tools.find((x) => x.name === name); if (!t) throw new Error(`unknown tool ${name}`);
  validate(t.inputSchema, args); return ser(await t.handler(client, args));
}
function validate(schema: any, args: any) {
  if (typeof args !== "object" || args === null) throw new Error("arguments must be an object");
  for (const k of schema.required ?? []) if (args[k] === undefined) throw new Error(`missing ${k}`);
  for (const [k, v] of Object.entries(args)) {
    const p = schema.properties?.[k]; if (!p) throw new Error(`unexpected argument ${k}`);
    if (p.pattern && !(typeof v === "string" && new RegExp(p.pattern).test(v))) throw new Error(`bad ${k}`);
    if (p.type === "integer" && !Number.isInteger(v)) throw new Error(`bad ${k}`);
  }
}
export type { Address };
