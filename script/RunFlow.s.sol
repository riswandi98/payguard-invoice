// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {InvoicePayments} from "../src/InvoicePayments.sol";

interface IERC20Approve {
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @notice Runs the full PayGuard flow end-to-end with one broadcaster key
///         playing both roles (payee and payer) — the demo path. In real use
///         the register/create steps are the payee's transactions and the
///         approve/pay steps are the payer's; the contract calls are the
///         same either way.
///
///         Required env:
///           REGISTRY_ADDRESS, INVOICES_ADDRESS, TUSD8_ADDRESS
///           PAYEE_NAME   — name to register for the broadcaster (payee role)
///           AMOUNT       — invoice amount in tUSD8 base units (6 decimals)
///         Optional env:
///           MEMO         — invoice memo/reference (default "DEMO-001")
///           LIFETIME     — invoice lifetime in seconds (default 86400)
///
///         Usage:
///           forge script script/RunFlow.s.sol --rpc-url aevum_testnet \
///             --broadcast --legacy --private-key $PRIVATE_KEY
contract RunFlow is Script {
    function run() external {
        PayeeRegistry registry = PayeeRegistry(vm.envAddress("REGISTRY_ADDRESS"));
        InvoicePayments invoices = InvoicePayments(vm.envAddress("INVOICES_ADDRESS"));
        address tusd8 = vm.envAddress("TUSD8_ADDRESS");
        string memory payeeName = vm.envString("PAYEE_NAME");
        uint256 amount = vm.envUint("AMOUNT");
        string memory memo = vm.envOr("MEMO", string("DEMO-001"));
        uint64 lifetime = uint64(vm.envOr("LIFETIME", uint256(86400)));

        address me = msg.sender;

        // --- payee role: register the name (skip if already ours) ---
        vm.startBroadcast();
        if (registry.resolve(payeeName) != me) {
            registry.register(payeeName);
        }
        uint256 invoiceId = invoices.createInvoice(amount, memo, uint64(block.timestamp) + lifetime);
        vm.stopBroadcast();
        console.log("Invoice created, id:", invoiceId);

        // --- payer role: approve exactly the amount, confirm, pay ---
        vm.startBroadcast();
        IERC20Approve(tusd8).approve(address(invoices), amount);
        invoices.payInvoice(invoiceId, payeeName);
        vm.stopBroadcast();

        // --- verify the receipt state ---
        InvoicePayments.Invoice memory inv = invoices.getInvoice(invoiceId);
        require(inv.status == InvoicePayments.Status.Paid, "invoice not Paid after flow");
        console.log("Invoice PAID. payer:", inv.payer, "payee:", inv.payee);
        console.log("Payee tUSD8 balance:", IERC20Approve(tusd8).balanceOf(inv.payee));
    }
}
