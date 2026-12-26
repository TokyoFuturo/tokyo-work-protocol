// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {TokyoWork} from "../src/TokyoWork.sol";
import {ITokyoWork as I} from "../src/ITokyoWork.sol";
import {MockToken, MockRegistry, MockTender} from "./Mocks.sol";

/// @dev An ERC-1271 delegate that refuses every signature.
contract RejectAll1271 {
    function isValidSignature(bytes32, bytes calldata) external pure returns (bytes4) { return 0xffffffff; }
}

/// What happens when poster and worker both want to change a job after `accept`. Terms are fixed at posting
/// (section 2), so an Active job has no agreed path to a new deadline, scope or price, and no agreed way out.
/// These tests pass on the current code and record the costs of the paths that remain.
contract ChangesAfterAcceptTest is Test {
    TokyoWork m; MockToken tok; MockRegistry reg; MockTender tender;
    address poster = address(0xA11CE); address worker = address(0xB0B); address sub = address(0x5AB); address sink = address(0x51);
    uint256 constant R = 1000e6; uint256 constant B = 100e6; uint256 constant AGENT = 7;
    bytes32 constant H = keccak256("work"); bytes32 constant WHY = keccak256("why");

    function setUp() public {
        vm.warp(1_800_000_000);
        reg = new MockRegistry();
        reg.setOwner(AGENT, worker);
        m = new TokyoWork(0, address(0), sink, address(reg), address(reg), address(0));
        tok = new MockToken();
        tender = new MockTender();
        address[3] memory who = [poster, worker, sub];
        for (uint256 i; i < 3; i++) {
            tok.mint(who[i], 1_000_000e6);
            vm.prank(who[i]); tok.approve(address(m), type(uint256).max);
        }
    }

    function _terms(address arbiter, uint16 rejectBps) internal view returns (I.Terms memory t) {
        t = I.Terms({token: address(tok), reward: R, bond: B, deadline: uint64(block.timestamp + 3 days), reviewWindow: 72 hours, escalateWindow: 48 hours, rulingWindow: 7 days,
            rejectBps: rejectBps, rulingLapseBps: 10_000, forfeitToPosterBps: 5000, arbiter: arbiter, admitter: address(0), reservedFor: address(0), reservedUntil: 0, contentHash: keccak256("text"), parent: bytes32(0)});
    }

    function _active(address arbiter, uint16 rejectBps) internal returns (bytes32 id) {
        vm.prank(poster); id = m.post(_terms(arbiter, rejectBps));
        vm.prank(worker); m.accept(id, AGENT);
    }

    function _lastFeedback() internal view returns (int128 value, string memory tag) {
        (, value, tag,) = reg.log(reg.n() - 1);
    }

    // ------------------------------------------------------------ 1. an Active job cannot be changed or left by agreement

    /// Neither party has a call that changes an Active job: `cancel` and `reserve` need `Open`, and nothing else touches terms.
    function test_activeJobCannotBeCancelledOrRetermedByThePoster() public {
        bytes32 id = _active(address(0xA2B), 1000);
        vm.prank(poster); vm.expectRevert(I.BadStatus.selector); m.cancel(id);
        vm.prank(poster); vm.expectRevert(I.BadStatus.selector); m.reserve(id, worker, uint64(block.timestamp + 1 days));
        assertEq(m.getJob(id).terms.deadline, uint64(block.timestamp + 3 days), "deadline as posted");
    }

    /// If both agree the worker needs more time, the old job can only run out. Expiry splits the bond with the sink and
    /// writes "unpaid" feedback for the worker, although nobody failed.
    function test_agreedExtensionMeansExpiryBondToSinkAndUnpaidFeedback() public {
        bytes32 id = _active(address(0xA2B), 1000);
        uint256 w0 = tok.balanceOf(worker);
        vm.warp(block.timestamp + 3 days + 1);
        m.expire(id);
        assertEq(uint8(m.statusOf(id)), uint8(I.Status.Refunded));
        assertEq(tok.balanceOf(worker), w0, "worker gets nothing back");
        assertEq(tok.balanceOf(sink), B / 2, "half the bond to the sink");
        (int128 v, string memory tag) = _lastFeedback();
        assertEq(v, -1); assertEq(tag, "unpaid");
    }

    /// The fast agreed way out is a placeholder delivery that the poster rejects. With no arbiter and rejectBps = 0
    /// the public record says the work was rejected and the worker gets "unpaid" feedback.
    function test_agreedUnwindViaPlaceholderIsRecordedAsRejectedUnpaid() public {
        bytes32 id = _active(address(0), 0);
        vm.prank(worker); m.deliver(id, keccak256("placeholder"));
        vm.prank(poster); m.reject(id, keccak256("we agreed to stop"));
        vm.expectEmit(true, true, true, true, address(m));
        emit I.JobSettled(id, poster, worker, address(tok), I.Outcome.RejectionStood, B, R, 0);
        m.settleRejection(id);
        assertEq(uint8(m.statusOf(id)), uint8(I.Status.Rejected));
        (int128 v, string memory tag) = _lastFeedback();
        assertEq(v, -1); assertEq(tag, "unpaid");
    }

    /// A price increase does have a path: a second job reserved for the same worker. Only decreases, scope and deadline
    /// changes lack one.
    function test_supplementWorksAsASecondReservedJob() public {
        bytes32 id = _active(address(0), 1000);
        I.Terms memory t = _terms(address(0), 1000);
        t.reward = 80e6; t.bond = 0; t.reservedFor = worker; t.reservedUntil = uint64(block.timestamp + 1 days);
        vm.prank(poster); bytes32 top = m.post(t);
        vm.prank(address(0xCAFE)); vm.expectRevert(I.NotReserved.selector); m.accept(top, 0);
        vm.prank(worker); m.accept(top, AGENT);
        assertEq(uint8(m.statusOf(id)), uint8(I.Status.Active));
        assertEq(uint8(m.statusOf(top)), uint8(I.Status.Active));
    }

    // ------------------------------------------------------------ 2. the sub-job budget is never given back

    function _parentWithChild(uint256 childReward) internal returns (bytes32 parent, bytes32 child) {
        parent = _active(address(0), 1000);
        I.Terms memory c = _terms(address(0), 1000);
        c.reward = childReward; c.bond = 0; c.deadline = uint64(block.timestamp + 2 days);
        vm.prank(worker); child = m.postSub(parent, c);
    }

    function _childTerms(uint256 reward) internal view returns (I.Terms memory c) {
        c = _terms(address(0), 1000);
        c.reward = reward; c.bond = 0; c.deadline = uint64(block.timestamp + 2 days);
    }

    /// Cancelling a child refunds its reward to the worker, but its reward still counts against the 90% cap, so
    /// cancel-and-repost (the only way to change a child's terms) uses the budget twice.
    function test_cancelledChildStillCountsAgainstTheSubJobCap() public {
        (bytes32 parent, bytes32 child) = _parentWithChild(900e6);
        vm.prank(worker); m.cancel(child);
        assertEq(m.subSpent(parent), 900e6, "cancelled child still counted");
        vm.prank(worker); vm.expectRevert(I.BadTerms.selector); m.postSub(parent, _childTerms(1000));
    }

    function test_expiredChildStillCountsAgainstTheSubJobCap() public {
        (bytes32 parent, bytes32 child) = _parentWithChild(900e6);
        vm.warp(block.timestamp + 2 days + 1);
        m.expire(child);
        assertEq(m.subSpent(parent), 900e6);
        vm.prank(worker); vm.expectRevert(I.BadTerms.selector); m.postSub(parent, _childTerms(1000));
    }

    /// A tender that cuts a child's reward returns the surplus but not the budget.
    function test_tenderCutOnAChildDoesNotReturnBudget() public {
        (bytes32 parent, bytes32 child) = _parentWithChild(900e6);
        tender.set(worker, MockTender.Phase.Awarded, keccak256(abi.encode(block.chainid, address(m), child)), sub, 300e6);
        vm.prank(worker); m.reserveFromTender(child, address(tender), bytes32(0));
        assertEq(m.getJob(child).terms.reward, 300e6);
        assertEq(m.subSpent(parent), 900e6, "budget counts the posted reward, not the live one");
        vm.prank(worker); vm.expectRevert(I.BadTerms.selector); m.postSub(parent, _childTerms(1000));
    }

    // ------------------------------------------------------------ 3. a delegated admitter is not asked as ERC-1271

    /// Section 9.6: "A signer that has code at the time of the call (which includes an account delegated by EIP-7702)
    /// is treated as ERC-1271". The reference tries the key first (C17), so a delegate that refuses does not stop it.
    function test_delegatedAdmitterKeyAdmitsWhileItsDelegateRefuses() public {
        uint256 pk = 0xBEEF; address adm = vm.addr(pk);
        vm.etch(adm, abi.encodePacked(hex"ef0100", address(new RejectAll1271())));
        I.Terms memory t = _terms(address(0), 1000); t.admitter = adm;
        vm.prank(poster); bytes32 id = m.post(t);
        uint64 dl = uint64(block.timestamp + 1 hours);
        bytes32 d = m.admissionDigest(id, worker, dl);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, d);
        assertEq(RejectAll1271(adm).isValidSignature(d, abi.encodePacked(r, s, v)), bytes4(0xffffffff), "delegate refuses");
        vm.prank(worker); m.acceptWithAdmission(id, 0, dl, abi.encodePacked(r, s, v));
        assertEq(uint8(m.statusOf(id)), uint8(I.Status.Active));
    }
}
