// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {ITokyoWork} from "./ITokyoWork.sol";

interface IERC20Min { function transfer(address, uint256) external returns (bool); function approve(address, uint256) external returns (bool); function balanceOf(address) external view returns (uint256); }

/// @title SplitWorker: a team that works a TokyoWork job as one worker and splits what it earns by fixed shares.
/// @notice DRAFT, local, unaudited. An optional extension in the sense that the market knows nothing about it: to the market this is a plain worker address. No owner, no admin, shares are fixed at deployment.
///         Members fund the bond by sending the token to this contract before `accept`. Whatever the market pays this address (reward plus the returned bond) is divided by `distribute`, which anyone can call.
///         Each member then pulls their own part with `withdraw`, so one member who cannot receive the token cannot block the others.
contract SplitWorker {
    ITokyoWork public immutable market;           // the only market this team works in; fixed at deployment so no member can point the team's money at a fake market
    address[] public members;
    uint16[] public shares;                       // basis points, sum = 10_000
    mapping(address => bool) public isMember;
    mapping(address => mapping(address => uint256)) public pending;   // member => token => amount
    mapping(address => uint256) public accounted;                     // token => amount already assigned to members

    event Distributed(address indexed token, uint256 amount);
    event Withdrawn(address indexed token, address indexed member, address to, uint256 amount);

    error NotMember();
    error BadShares();
    error NothingPending();
    error Failed();

    constructor(ITokyoWork market_, address[] memory members_, uint16[] memory shares_) {
        market = market_;
        if (members_.length == 0 || members_.length != shares_.length || members_.length > 32) revert BadShares();
        uint256 sum;
        for (uint256 i; i < members_.length; i++) {
            if (members_[i] == address(0) || isMember[members_[i]] || shares_[i] == 0) revert BadShares();
            isMember[members_[i]] = true; sum += shares_[i];
        }
        if (sum != 10_000) revert BadShares();
        members = members_; shares = shares_;
    }

    modifier onlyMember() { if (!isMember[msg.sender]) revert NotMember(); _; }

    // the team acts through any member; the market sees this contract as the worker
    /// @dev The bond is pulled from the calling member (who must have approved this contract), never from the team's balance, and the market is approved for exactly that bond and then for nothing. The bond comes back to the team with the reward and is split by share.
    function accept(bytes32 id, uint256 agentId) external onlyMember {
        ITokyoWork.Job memory j = market.getJob(id);
        uint256 bond = j.terms.bond;
        if (bond > 0) {
            (bool ok, bytes memory r) = j.terms.token.call(abi.encodeWithSelector(0x23b872dd, msg.sender, address(this), bond));
            if (!ok || (r.length != 0 && !(r.length == 32 && abi.decode(r, (uint256)) == 1))) revert Failed();
            IERC20Min(j.terms.token).approve(address(market), bond);
        }
        market.accept(id, agentId);
        if (bond > 0) IERC20Min(j.terms.token).approve(address(market), 0);
    }
    function deliver(bytes32 id, bytes32 deliverable) external onlyMember { market.deliver(id, deliverable); }
    function dispute(bytes32 id) external onlyMember { market.dispute(id); }

    /// @notice Pull any credit the market holds for this team (a payout that could not be sent directly).
    function claimCredit(address token) external { market.withdraw(token, address(this)); }

    /// @notice Anyone: assign everything the team holds in `token` and has not yet assigned, by share. The last member takes the rounding remainder.
    function distribute(address token) external {
        uint256 amount = IERC20Min(token).balanceOf(address(this)) - accounted[token];
        if (amount == 0) revert NothingPending();
        uint256 n = members.length; uint256 given;
        for (uint256 i; i < n; i++) {
            uint256 part = i == n - 1 ? amount - given : (amount * shares[i]) / 10_000;
            given += part; pending[members[i]][token] += part;
        }
        accounted[token] += amount;
        emit Distributed(token, amount);
    }

    function withdraw(address token, address to) external {
        uint256 a = pending[msg.sender][token];
        if (a == 0) revert NothingPending();
        pending[msg.sender][token] = 0; accounted[token] -= a;
        (bool ok, bytes memory r) = token.call(abi.encodeWithSelector(0xa9059cbb, to, a));
        if (!ok || (r.length != 0 && !(r.length == 32 && abi.decode(r, (uint256)) == 1))) revert Failed();
        emit Withdrawn(token, msg.sender, to, a);
    }
}
