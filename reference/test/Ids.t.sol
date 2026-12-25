// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {ITokyoWork, ITokyoWorkAwards, ITokyoWorkSubJobs, ITokyoWorkReputation, ITokyoWorkAdmission, ITokyoWorkAgentJobs, ITokyoWorkBatch} from "../src/ITokyoWork.sol";
import {IAgentControl, IAgentSale} from "../src/IAgentHandover.sol";
import {TokyoWork} from "../src/TokyoWork.sol";

contract IdsTest is Test {
    /// @dev The ids written in the draft (section 12). If an interface changes, this fails and the draft must change with it.
    function test_interface_ids_match_the_draft() public pure {
        assertEq(type(ITokyoWork).interfaceId, bytes4(0xa3cc1306));
        assertEq(type(ITokyoWorkAwards).interfaceId, bytes4(0x7cefb23c));
        assertEq(type(ITokyoWorkSubJobs).interfaceId, bytes4(0x18a83f07));
        assertEq(type(ITokyoWorkReputation).interfaceId, bytes4(0xdb955c17));
        assertEq(type(ITokyoWorkAdmission).interfaceId, bytes4(0xcbba48d1));
        assertEq(type(ITokyoWorkAgentJobs).interfaceId, bytes4(0xdf446049));
        assertEq(type(ITokyoWorkBatch).interfaceId, bytes4(0xcb394ead));
        assertEq(type(IAgentControl).interfaceId, bytes4(0x05d7ceea));
        assertEq(type(IAgentSale).interfaceId, bytes4(0x77bf82fd));
    }
    function test_market_reports_every_extension() public {
        TokyoWork m = new TokyoWork(0, address(0), address(1), address(0), address(0), address(0));
        assertTrue(m.supportsInterface(0x01ffc9a7)); assertTrue(m.supportsInterface(0xa3cc1306)); assertTrue(m.supportsInterface(0x7cefb23c)); assertTrue(m.supportsInterface(0x18a83f07));
        assertFalse(m.supportsInterface(0xdb955c17), "reputation id only when a registry is configured"); assertTrue(m.supportsInterface(0xcbba48d1)); assertTrue(m.supportsInterface(0xdf446049)); assertTrue(m.supportsInterface(0xcb394ead));
        assertFalse(m.supportsInterface(0xffffffff)); assertFalse(m.supportsInterface(0x77bf82fd));
    }
}
