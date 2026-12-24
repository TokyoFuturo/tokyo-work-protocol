// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {TokyoWork} from "../src/TokyoWork.sol";
import {JobStats} from "../src/JobStats.sol";
import {ITokyoWork as I} from "../src/ITokyoWork.sol";
import {MockToken} from "./Mocks.sol";

contract JobStatsTest is Test {
    TokyoWork m; MockToken tok; JobStats st;
    address p1 = address(0xA1); address p2 = address(0xA2); address w = address(0xB0B); address w2 = address(0xB0C);
    uint256 constant R = 100e6;

    function setUp() public {
        vm.warp(1_800_000_000);
        m = new TokyoWork(0, address(0), address(0x51), address(0), address(0), address(0));
        tok = new MockToken(); st = new JobStats();
        address[4] memory who = [p1, p2, w, w2];
        for (uint256 i; i < 4; i++) { tok.mint(who[i], 1e12); vm.prank(who[i]); tok.approve(address(m), type(uint256).max); }
    }
    function _post(address poster) internal returns (bytes32 id) {
        I.Terms memory t = I.Terms({token: address(tok), reward: R, bond: 0, deadline: uint64(block.timestamp + 3 days), reviewWindow: 1 days, escalateWindow: 1 days, rulingWindow: 1 days,
            rejectBps: 0, rulingLapseBps: 0, forfeitToPosterBps: 0, arbiter: address(0), admitter: address(0), reservedFor: address(0), reservedUntil: 0, contentHash: bytes32(0), parent: bytes32(0)});
        vm.prank(poster); id = m.post(t);
    }
    function _paid(address poster, address worker) internal returns (bytes32 id) {
        id = _post(poster);
        vm.prank(worker); m.accept(id, 0);
        vm.prank(worker); m.deliver(id, keccak256("work"));
        vm.prank(poster); m.approve(id);
    }

    function test_counts_paid_jobs_once_and_counterparties_not_repeats() public {
        bytes32 a = _paid(p1, w); bytes32 b = _paid(p1, w); bytes32 c = _paid(p2, w);
        st.record(m, a); st.record(m, b); st.record(m, c);
        JobStats.Stats memory s = st.statsOf(address(m), w);
        assertEq(s.paid, 3); assertEq(s.counterparties, 2); assertEq(s.rejected, 0);
        assertEq(st.paidVolume(address(m), w, address(tok)), 3 * R);
        vm.expectRevert(JobStats.AlreadyRecorded.selector); st.record(m, a);
    }

    function test_wash_trading_between_two_wallets_raises_paid_not_counterparties() public {
        for (uint256 i; i < 5; i++) st.record(m, _paid(p1, w));
        JobStats.Stats memory s = st.statsOf(address(m), w);
        assertEq(s.paid, 5); assertEq(s.counterparties, 1);
    }

    function test_unfinished_and_unaccepted_jobs_cannot_be_recorded() public {
        bytes32 id = _post(p1);
        vm.expectRevert(JobStats.NotFinished.selector); st.record(m, id);            // Open
        vm.prank(w); m.accept(id, 0);
        vm.expectRevert(JobStats.NotFinished.selector); st.record(m, id);            // Active
        bytes32 c = _post(p1); vm.prank(p1); m.cancel(c);                            // cancelled before anyone accepted
        vm.expectRevert(JobStats.NotFinished.selector); st.record(m, c);
    }

    function test_abandoned_job_counts_as_refunded_for_the_worker() public {
        bytes32 id = _post(p1);
        vm.prank(w); m.accept(id, 0);
        vm.warp(block.timestamp + 4 days);
        m.expire(id);
        st.record(m, id);
        JobStats.Stats memory s = st.statsOf(address(m), w);
        assertEq(s.refunded, 1); assertEq(s.paid, 0); assertEq(s.counterparties, 1);
    }
}
