// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {ITokyoWork} from "./ITokyoWork.sol";

/// @title Erc8183ReadAdapter
/// @notice Read-only view of a Tokyo Work market in the shape ERC-8183 uses (`getJob(uint256)` returning a `Job` with a `JobStatus`), so tools that already read ERC-8183 jobs can read TWP jobs. It holds no funds and has no write function.
/// @dev The 8183 `jobId` is the job's INDEX in the market's append-only list (`idAt(jobId)`), because 8183 ids are `uint256` and TWP ids are `bytes32`. Fields that TWP does not have are reported as zero, and fields that mean something different are listed here:
///      client = poster; provider = worker, or the reserved worker while Open; evaluator = poster (the poster approves or rejects; an arbiter rules only on disputes); budget = reward; expiredAt = the job's deadline; description = the lower-case hex of `contentHash` (the text itself is off chain); hook = zero.
///      Status mapping: Open -> Open; Active -> Funded (escrow is funded from the start, a worker has accepted); Delivered, RejectPending, Disputed -> Submitted (not yet decided); Paid -> Completed; Rejected, Cancelled -> Rejected; Refunded -> Expired.
///      ERC-8183 has no partial payment, so a job where the worker was paid only part of the reward (status Rejected in TWP, `workerBpsOf` above zero) is reported as Rejected here; `JobStats` counts it as partial.
///      The write path of ERC-8183 is NOT adapted: TWP has a worker accept step with an optional bond, and a poster cannot accept its own job, so a faithful shim would lose bonds, disputes and reputation. See NOT-DONE.md.
contract Erc8183ReadAdapter {
    enum JobStatus { Open, Funded, Submitted, Completed, Rejected, Expired }

    struct Job {
        uint256 id;
        address client;
        address provider;
        address evaluator;
        string description;
        uint256 budget;
        uint256 expiredAt;
        JobStatus status;
        address hook;
    }

    ITokyoWork public immutable market;

    error InvalidJob();

    constructor(ITokyoWork market_) { market = market_; }

    function getJob(uint256 jobId) external view returns (Job memory j) {
        if (jobId >= market.count()) revert InvalidJob();
        bytes32 id = market.idAt(jobId);
        ITokyoWork.Job memory t = market.getJob(id);
        j.id = jobId;
        j.client = t.poster;
        j.provider = t.worker != address(0) ? t.worker : (t.terms.reservedFor != address(0) && t.status == ITokyoWork.Status.Open && block.timestamp < t.terms.reservedUntil ? t.terms.reservedFor : address(0));
        j.evaluator = t.poster;
        j.description = _hex(t.terms.contentHash);
        j.budget = t.terms.reward;
        j.expiredAt = t.terms.deadline;
        j.status = statusOf(t.status);
        j.hook = address(0);
    }

    function statusOf(ITokyoWork.Status s) public pure returns (JobStatus) {
        if (s == ITokyoWork.Status.Open) return JobStatus.Open;
        if (s == ITokyoWork.Status.Active) return JobStatus.Funded;
        if (s == ITokyoWork.Status.Delivered || s == ITokyoWork.Status.RejectPending || s == ITokyoWork.Status.Disputed) return JobStatus.Submitted;
        if (s == ITokyoWork.Status.Paid) return JobStatus.Completed;
        if (s == ITokyoWork.Status.Rejected || s == ITokyoWork.Status.Cancelled) return JobStatus.Rejected;
        if (s == ITokyoWork.Status.Refunded) return JobStatus.Expired;
        revert InvalidJob();   // None
    }

    function _hex(bytes32 h) private pure returns (string memory) {
        bytes memory a = "0123456789abcdef"; bytes memory out = new bytes(66);
        out[0] = "0"; out[1] = "x";
        for (uint256 i; i < 32; i++) { out[2 + i * 2] = a[uint8(h[i]) >> 4]; out[3 + i * 2] = a[uint8(h[i]) & 0x0f]; }
        return string(out);
    }
}
