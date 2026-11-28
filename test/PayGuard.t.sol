// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {InvoicePayments} from "../src/InvoicePayments.sol";
import {MockTUSD8} from "./MockTUSD8.sol";

contract PayGuardTest is Test {
    PayeeRegistry internal registry;
    InvoicePayments internal invoices;
    MockTUSD8 internal token;

    address internal payee = address(0xBEEF);
    address internal payer = address(0xCA11);
    address internal stranger = address(0xD00D);

    string internal constant PAYEE_NAME = "toko-berkah";
    uint256 internal constant AMOUNT = 25_000_000; // 25 tUSD8

    event InvoicePaid(
        uint256 indexed invoiceId,
        address indexed payer,
        address indexed payee,
        uint256 amount,
        uint256 timestamp
    );

    function setUp() public {
        registry = new PayeeRegistry();
        token = new MockTUSD8();
        invoices = new InvoicePayments(address(token), address(registry));

        token.mint(payer, 1_000_000_000); // 1,000 tUSD8
        vm.prank(payee);
        registry.register(PAYEE_NAME);
    }

    function _createInvoice(uint256 amount, uint64 lifetime) internal returns (uint256 id) {
        vm.prank(payee);
        id = invoices.createInvoice(amount, "INV-2026-001", uint64(block.timestamp) + lifetime);
    }

    function _approveAndPay(uint256 id, string memory expectedName) internal {
        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT);
        invoices.payInvoice(id, expectedName);
        vm.stopPrank();
    }

    // ---------- happy path ----------

    function test_EndToEnd_RegisterCreateConfirmPay() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);

        uint256 payeeBefore = token.balanceOf(payee);
        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT);
        vm.expectEmit(true, true, true, true);
        emit InvoicePaid(id, payer, payee, AMOUNT, block.timestamp);
        invoices.payInvoice(id, PAYEE_NAME);
        vm.stopPrank();

        assertEq(token.balanceOf(payee), payeeBefore + AMOUNT, "payee must receive the exact amount");
        InvoicePayments.Invoice memory inv = invoices.getInvoice(id);
        assertEq(uint256(inv.status), uint256(InvoicePayments.Status.Paid));
        assertEq(inv.payer, payer);
        assertEq(inv.amount, AMOUNT);
    }

    /// The core fix versus amount-parameterised checkouts: the payer cannot
    /// choose an amount at all. Even with a much larger allowance, exactly
    /// the invoiced amount moves — never more, never less.
    function test_PayMovesExactAmount_EvenWithLargerAllowance() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);

        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT * 100);
        invoices.payInvoice(id, PAYEE_NAME);
        vm.stopPrank();

        assertEq(token.balanceOf(payee), AMOUNT, "exactly the invoiced amount must move");
        assertEq(token.allowance(payer, address(invoices)), AMOUNT * 99);
    }

    // ---------- Confirmation of Payee ----------

    function test_PayReverts_OnPayeeNameMismatch() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);

        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT);
        vm.expectRevert(
            abi.encodeWithSelector(InvoicePayments.PayeeNameMismatch.selector, id)
        );
        invoices.payInvoice(id, "toko-berkan"); // one character off
        vm.stopPrank();

        assertEq(token.balanceOf(payee), 0);
        InvoicePayments.Invoice memory inv = invoices.getInvoice(id);
        assertEq(uint256(inv.status), uint256(InvoicePayments.Status.Open));
    }

    function test_PayReverts_WhenPayeeNotRegistered() public {
        vm.prank(stranger);
        uint256 id = invoices.createInvoice(AMOUNT, "no-name invoice", uint64(block.timestamp) + 1 days);

        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT);
        vm.expectRevert(
            abi.encodeWithSelector(InvoicePayments.PayeeNotRegistered.selector, stranger)
        );
        invoices.payInvoice(id, "anything");
        vm.stopPrank();
    }

    // ---------- amount / allowance safety ----------

    function test_PayReverts_WhenAllowanceTooSmall() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);

        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT - 1); // one micro-unit short
        // The payment contract converts any token-side failure (here the
        // mock's insufficient-allowance revert) into its own TransferFailed.
        vm.expectRevert(InvoicePayments.TransferFailed.selector);
        invoices.payInvoice(id, PAYEE_NAME);
        vm.stopPrank();
    }

    function test_CreateReverts_OnZeroAmount() public {
        vm.prank(payee);
        vm.expectRevert(InvoicePayments.InvalidAmount.selector);
        invoices.createInvoice(0, "zero", uint64(block.timestamp) + 1 days);
    }

    // ---------- expiry / lifecycle ----------

    function test_PayReverts_WhenInvoiceExpired() public {
        uint256 id = _createInvoice(AMOUNT, 1 hours);
        vm.warp(block.timestamp + 1 hours + 1 seconds);

        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT);
        vm.expectRevert(
            abi.encodeWithSelector(
                InvoicePayments.InvoiceExpired.selector, id, uint64(block.timestamp - 1 seconds - 0)
            )
        );
        invoices.payInvoice(id, PAYEE_NAME);
        vm.stopPrank();
    }

    function test_CreateReverts_OnPastExpiry() public {
        vm.prank(payee);
        vm.expectRevert(InvoicePayments.InvalidExpiry.selector);
        invoices.createInvoice(AMOUNT, "past", uint64(block.timestamp));
    }

    function test_DoublePayReverts() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);
        _approveAndPay(id, PAYEE_NAME);

        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT);
        vm.expectRevert(
            abi.encodeWithSelector(
                InvoicePayments.InvoiceNotOpen.selector, id, InvoicePayments.Status.Paid
            )
        );
        invoices.payInvoice(id, PAYEE_NAME);
        vm.stopPrank();

        assertEq(token.balanceOf(payee), AMOUNT, "payee must not be paid twice");
    }

    function test_Cancel_UnpaidInvoice_ThenPayReverts() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);

        vm.prank(payee);
        invoices.cancelInvoice(id);

        InvoicePayments.Invoice memory inv = invoices.getInvoice(id);
        assertEq(uint256(inv.status), uint256(InvoicePayments.Status.Cancelled));

        vm.startPrank(payer);
        token.approve(address(invoices), AMOUNT);
        vm.expectRevert(
            abi.encodeWithSelector(
                InvoicePayments.InvoiceNotOpen.selector, id, InvoicePayments.Status.Cancelled
            )
        );
        invoices.payInvoice(id, PAYEE_NAME);
        vm.stopPrank();
    }

    function test_CancelReverts_ForNonCreator() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);

        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(InvoicePayments.NotInvoiceCreator.selector, id, stranger)
        );
        invoices.cancelInvoice(id);
    }

    function test_CancelReverts_AfterPayment() public {
        uint256 id = _createInvoice(AMOUNT, 7 days);
        _approveAndPay(id, PAYEE_NAME);

        vm.prank(payee);
        vm.expectRevert(
            abi.encodeWithSelector(
                InvoicePayments.InvoiceNotOpen.selector, id, InvoicePayments.Status.Paid
            )
        );
        invoices.cancelInvoice(id);
    }

    // ---------- registry rules ----------

    function test_Registry_SquattingGuard() public {
        // A second address cannot claim a name the payee already owns.
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(PayeeRegistry.NameTaken.selector, PAYEE_NAME, payee)
        );
        registry.register(PAYEE_NAME);
    }

    function test_Registry_RenameReleasesOldName() public {
        vm.prank(payee);
        registry.register("berkah-shop");

        assertEq(registry.resolve(PAYEE_NAME), address(0), "old name must be freed");
        assertEq(registry.resolve("berkah-shop"), payee);
        assertEq(registry.nameOf(payee), "berkah-shop");

        // The freed name can now be claimed by someone else.
        vm.prank(stranger);
        registry.register(PAYEE_NAME);
        assertEq(registry.resolve(PAYEE_NAME), stranger);
    }

    function test_Registry_ReleaseFreesName() public {
        vm.prank(payee);
        registry.release();

        assertEq(registry.nameOf(payee), "");
        assertEq(registry.resolve(PAYEE_NAME), address(0));

        vm.prank(stranger);
        registry.register(PAYEE_NAME);
        assertEq(registry.resolve(PAYEE_NAME), stranger);
    }

    function test_Registry_NameValidation() public {
        vm.startPrank(stranger);
        vm.expectRevert(abi.encodeWithSelector(PayeeRegistry.NameTooShort.selector, 2));
        registry.register("ab");

        vm.expectRevert(abi.encodeWithSelector(PayeeRegistry.InvalidCharacter.selector, 0, bytes1("A")));
        registry.register("Abc-shop");

        vm.expectRevert(abi.encodeWithSelector(PayeeRegistry.InvalidEdgeCharacter.selector, true));
        registry.register("-abc");
        vm.stopPrank();
    }
}
