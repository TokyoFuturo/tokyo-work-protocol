// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {ITokyoWork, ITokyoWorkPanel} from "./ITokyoWork.sol";

/// @title PanelArbiter: a BINDING panel. A fixed set of members vote on a disputed job; when `threshold` agree the panel calls `resolve` on the market.
/// @notice Reference only. An ADVISORY panel is the same thing with a single arbiter address that merely reads the panel's votes (see PanelVote events) before it rules.
contract PanelArbiter is ITokyoWorkPanel {
    ITokyoWork public immutable market;
    uint256 public immutable threshold;
    mapping(address => bool) public isMember;
    mapping(bytes32 => mapping(address => bool)) public voted;
    mapping(bytes32 => uint256) public yes;
    mapping(bytes32 => uint256) public no;

    error NotMember(); error AlreadyVoted(); error NotMyDispute(); error Closed();

    constructor(ITokyoWork market_, address[] memory members, uint256 threshold_) {
        require(threshold_ > members.length / 2 && threshold_ <= members.length, "threshold");
        market = market_; threshold = threshold_;
        for (uint256 i; i < members.length; i++) { require(!isMember[members[i]] && members[i] != address(0), "members"); isMember[members[i]] = true; }
    }

    function vote(bytes32 id, bool workerWins) external {
        if (!isMember[msg.sender]) revert NotMember();
        ITokyoWork.Job memory j = market.getJob(id);
        if (j.terms.arbiter != address(this) || msg.sender == j.poster || msg.sender == j.worker) revert NotMyDispute();
        if (j.status != ITokyoWork.Status.Disputed) revert Closed();
        if (voted[id][msg.sender]) revert AlreadyVoted();
        voted[id][msg.sender] = true;
        emit PanelVote(id, msg.sender, workerWins);
        if (workerWins) { if (++yes[id] >= threshold) market.resolve(id, 10_000); }
        else { if (++no[id] >= threshold) market.resolve(id, 0); }
    }
}
