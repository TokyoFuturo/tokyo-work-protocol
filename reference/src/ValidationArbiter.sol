// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {ITokyoWork} from "./ITokyoWork.sol";

/// @dev The part of the ERC-8004 validation registry this arbiter reads (draft read 24 Dec 2026; verify against the final text).
interface IValidationRegistry {
    function getValidationStatus(bytes32 requestHash) external view returns (address validatorAddress, uint256 agentId, uint8 response, bytes32 responseHash, string memory tag, uint256 lastUpdate);
}

/// @title ValidationArbiter: an arbiter for TokyoWork jobs that rules by an ERC-8004 validation result, so a disputed job can be settled by a machine validator with no human in the loop.
/// @notice DRAFT, local, unaudited. No owner, no admin. How it works:
///         1. The poster posts the job with `arbiter = address(this)` and, while the job is still Open, calls `bind(id, validator)` once. A worker should refuse a job that names this arbiter but is not bound.
///         2. After a rejection and a dispute, the worker (or the poster) asks the validator for a validation whose requestHash is `market.receiptOf(id)`. That value already commits to chain, market, job, worker, deliverable and delivery time, so a result for another job or another delivery cannot be replayed.
///         3. Anyone calls `rule(id)`. If the registry holds a response for that requestHash from the bound validator, for the agent id the worker used, this contract calls `resolve(id, response * 100)`: a response of 100 pays the worker in full, 0 pays the poster in full, anything between splits.
///         If no response arrives inside the ruling window the market's own lapse rule applies (`settleLapsedRuling`), so a silent validator cannot stall funds.
contract ValidationArbiter {
    ITokyoWork public immutable market;
    IValidationRegistry public immutable registry;
    mapping(bytes32 => address) public validatorOf;

    event Bound(bytes32 indexed id, address indexed validator);
    event Ruled(bytes32 indexed id, address indexed validator, uint8 response);

    error NotPoster();
    error NotMine();       // the job does not name this contract as arbiter
    error BadStatus();
    error AlreadyBound();
    error NotBound();
    error NoResult();      // the registry has no (matching) response yet
    error BadResponse();
    error LapseTooLow();   // the job pays the worker too little if the validator stays silent

    /// @dev A validator may update its response (soft result first, final later). A result is final only after it has stood this long; anyone may call `rule` after that.
    uint256 public constant FINALITY_DELAY = 1 hours;
    uint16 public constant MIN_LAPSE_BPS = 5000;

    constructor(ITokyoWork market_, IValidationRegistry registry_) { market = market_; registry = registry_; }

    function bind(bytes32 id, address validator) external {
        ITokyoWork.Job memory j = market.getJob(id);
        if (msg.sender != j.poster) revert NotPoster();
        if (j.terms.arbiter != address(this)) revert NotMine();
        if (j.status != ITokyoWork.Status.Open) revert BadStatus();   // terms must be visible before a worker commits a bond
        if (validatorOf[id] != address(0)) revert AlreadyBound();
        if (j.terms.rulingLapseBps < MIN_LAPSE_BPS) revert LapseTooLow();   // a poster must not bind a validator and keep the work if it goes silent
        if (validator == address(0)) revert NotBound();
        validatorOf[id] = validator;
        emit Bound(id, validator);
    }

    function rule(bytes32 id) external {
        address validator = validatorOf[id];
        if (validator == address(0)) revert NotBound();
        ITokyoWork.Job memory j = market.getJob(id);
        if (j.status != ITokyoWork.Status.Disputed) revert BadStatus();
        bytes32 requestHash = market.receiptOf(id);
        (address v, uint256 agentId, uint8 response, bytes32 responseHash, , uint256 last) = registry.getValidationStatus(requestHash);
        // In the ERC-8004 reference registry a request that is still pending reads as response 0 with a non-zero lastUpdate and an empty responseHash.
        // So a result counts only if the validator also supplied a response hash.
        if (responseHash == bytes32(0) || last == 0 || v != validator || agentId != j.agentId || j.agentId == 0 || block.timestamp < last + FINALITY_DELAY) revert NoResult();
        if (response > 100) revert BadResponse();
        market.resolve(id, uint16(response) * 100);
        emit Ruled(id, validator, response);
    }
}
