// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {ITokyoWork} from "./ITokyoWork.sol";

/// @title JobStats
/// @notice Reference companion: per-worker counters read from finished jobs of any ITokyoWork market. It is not part of the core, has no owner and no state that anyone cannot reproduce from events.
/// @dev `record` is permissionless and counts each (market, job) once. Counts are facts about the market, not a score. The number a consumer should care about is `counterparties`: wash trading between two wallets raises `paid` but not `counterparties`.
contract JobStats {
    struct Stats {
        uint32 paid;            // jobs that ended Paid in full
        uint32 split;           // jobs where the worker was paid part of the reward (a split ruling, or a standing rejection that pays a share)
        uint32 rejected;        // jobs where the worker was paid nothing after a rejection or ruling
        uint32 refunded;        // jobs that ended Refunded (the worker abandoned or ran out of time)
        uint32 counterparties;  // distinct posters among all counted jobs
    }

    mapping(address market => mapping(address worker => Stats)) private _stats;
    mapping(address market => mapping(address worker => mapping(address token => uint256))) private _paidVolume;
    mapping(address market => mapping(address worker => mapping(address poster => bool))) private _seen;
    mapping(address market => mapping(bytes32 id => bool)) public recorded;

    event Recorded(address indexed market, bytes32 indexed id, address indexed worker, ITokyoWork.Status status);

    error NotFinished();
    error AlreadyRecorded();
    error NoWorker();

    function record(ITokyoWork market, bytes32 id) external {
        if (recorded[address(market)][id]) revert AlreadyRecorded();
        ITokyoWork.Job memory j = market.getJob(id);
        ITokyoWork.Status s = j.status;
        if (s != ITokyoWork.Status.Paid && s != ITokyoWork.Status.Rejected && s != ITokyoWork.Status.Refunded) revert NotFinished();
        if (j.worker == address(0)) revert NoWorker();
        recorded[address(market)][id] = true;
        Stats storage st = _stats[address(market)][j.worker];
        if (s == ITokyoWork.Status.Paid) {
            st.paid++;
            _paidVolume[address(market)][j.worker][j.terms.token] += j.terms.reward;
        } else if (s == ITokyoWork.Status.Rejected) {
            uint16 bps = market.workerBpsOf(id);
            if (bps > 0) { st.split++; _paidVolume[address(market)][j.worker][j.terms.token] += (j.terms.reward * bps) / 10_000; }
            else st.rejected++;
        } else {
            st.refunded++;
        }
        if (!_seen[address(market)][j.worker][j.poster]) { _seen[address(market)][j.worker][j.poster] = true; st.counterparties++; }
        emit Recorded(address(market), id, j.worker, s);
    }

    function statsOf(address market, address worker) external view returns (Stats memory) { return _stats[market][worker]; }

    /// @notice Sum of what the worker was paid from the reward, in `token`: the full reward for a Paid job, the share for a partial one (bond excluded).
    function paidVolume(address market, address worker, address token) external view returns (uint256) { return _paidVolume[market][worker][token]; }
}
