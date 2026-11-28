// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {InvoicePayments} from "../src/InvoicePayments.sol";

/// @notice Deploys PayGuard to Aevum testnet (chain 44005).
///         Usage (legacy transactions — Aevum is a Shanghai EVM):
///           forge script script/Deploy.s.sol --rpc-url aevum_testnet \
///             --broadcast --legacy --private-key $PRIVATE_KEY
///         tUSD8 defaults to the real testnet token; override with env
///         TUSD8_ADDRESS for other deployments.
contract Deploy is Script {
    address internal constant TUSD8_TESTNET = 0x456569838f1d43009A91ebA4263147Afd7233483;

    function run() external {
        address tusd8 = vm.envOr("TUSD8_ADDRESS", TUSD8_TESTNET);

        vm.startBroadcast();
        PayeeRegistry registry = new PayeeRegistry();
        InvoicePayments invoices = new InvoicePayments(tusd8, address(registry));
        vm.stopBroadcast();

        console.log("PayeeRegistry:  ", address(registry));
        console.log("InvoicePayments:", address(invoices));
        console.log("tUSD8:          ", tusd8);
    }
}
