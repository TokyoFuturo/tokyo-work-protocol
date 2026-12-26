// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {TokyoWork} from "../src/TokyoWork.sol";
import {ITokyoWork} from "../src/ITokyoWork.sol";
import {JuryArbiter} from "../src/JuryArbiter.sol";
import {PanelArbiter} from "../src/PanelArbiter.sol";
import {ValidationArbiter, IValidationRegistry} from "../src/ValidationArbiter.sol";
import {ChainlinkVrfSource, IVRFV2PlusWrapper} from "../src/ChainlinkVrfSource.sol";

/// @notice TEST NETWORK ONLY. WRITTEN, NOT RUN. The owner runs it with their own key (`--account` or hardware wallet; never a key in a file or the shell history).
///         Reads every setting from the environment so no value is hard-coded here. See ../../TESTNET-RUNBOOK.md.
///   Required: BOND_TOKEN (an ERC-20 on the test network), SINK, FEE_RECIPIENT (use the sink if no fee).
///   Optional: IDENTITY, REPUTATION (ERC-8004 registries; leave unset for none), VALIDATION (ERC-8004 validation registry),
///             VRF_WRAPPER (a Chainlink VRF v2.5 wrapper on this network: deploys ChainlinkVrfSource and names it as the jury's source; fund it with native token afterwards),
///             RANDOM_SOURCE (any other contract that calls fulfillRandomness; used only if VRF_WRAPPER is unset), neither set = weak fallback only. FEE_BPS (default 0).
contract DeployTestnet is Script {
    function run() external {
        require(block.chainid != 1 && block.chainid != 8453 && block.chainid != 42161 && block.chainid != 10 && block.chainid != 56 && block.chainid != 4663, "mainnet chain id refused");
        address bondToken = vm.envAddress("BOND_TOKEN");
        address sink = vm.envAddress("SINK");
        address feeRecipient = vm.envOr("FEE_RECIPIENT", sink);
        address identity = vm.envOr("IDENTITY", address(0));
        address reputation = vm.envOr("REPUTATION", address(0));
        address validation = vm.envOr("VALIDATION", address(0));
        address rnd = vm.envOr("RANDOM_SOURCE", address(0));
        address vrfWrapper = vm.envOr("VRF_WRAPPER", address(0));
        uint16 feeBps = uint16(vm.envOr("FEE_BPS", uint256(0)));

        vm.startBroadcast();
        (, address deployer,) = vm.readCallers();
        TokyoWork market = new TokyoWork(feeBps, feeRecipient, sink, reputation, identity, address(0));
        if (vrfWrapper != address(0)) {
            // the source names the jury and the jury names the source: the jury is the transaction after the source, from the same sender
            address predictedJury = vm.computeCreateAddress(deployer, vm.getNonce(deployer) + 1);
            ChainlinkVrfSource src = new ChainlinkVrfSource(IVRFV2PlusWrapper(vrfWrapper), predictedJury, 1_500_000, 3);
            rnd = address(src); console2.log("ChainlinkVrfSource", rnd);
        }
        JuryArbiter.Config memory c = JuryArbiter.Config({
            bondToken: bondToken, randomSource: rnd, sink: sink, minStake: 100e6, missedSlash: 10e6, caseFee: 1e6, appealBond: 5e6,
            seats1: 3, quorum1: 2, seats2: 5, quorum2: 3, commitWindow: 1 hours, revealWindow: 1 hours, appealWindow: 1 hours, randomTimeout: 1 hours, weakWindow: 1 hours
        });
        JuryArbiter jury = new JuryArbiter(ITokyoWork(address(market)), c);
        if (validation != address(0)) {
            ValidationArbiter va = new ValidationArbiter(ITokyoWork(address(market)), IValidationRegistry(validation));
            console2.log("ValidationArbiter", address(va));
        }
        vm.stopBroadcast();
        console2.log("TokyoWork", address(market));
        if (vrfWrapper != address(0)) require(rnd != address(0) && ChainlinkVrfSource(payable(rnd)).jury() == address(jury), "source/jury address mismatch");
        console2.log("JuryArbiter", address(jury));
        console2.log("chainid", block.chainid);
    }
}
