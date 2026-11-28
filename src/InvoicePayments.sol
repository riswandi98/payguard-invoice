// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {PayeeRegistry} from "./PayeeRegistry.sol";

interface IERC20Transfer {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// @title InvoicePayments — exact-amount tUSD8 invoices with Confirmation of Payee.
/// @notice The flow this contract enforces:
///         1. A payee (merchant) creates an invoice for an EXACT amount of
///            tUSD8, with a memo/reference and an expiry.
///         2. Before paying, the payer must state the payee name they expect
///            to pay. The contract checks it against the name the payee
///            registered in PayeeRegistry for the invoice's payee address,
///            and reverts on any mismatch (Confirmation of Payee).
///         3. The amount is never a payment parameter: the contract moves
///            exactly the invoiced amount via transferFrom. Underpaying and
///            overpaying are impossible by construction — unlike checkout
///            templates where the caller picks the amount and any dust
///            payment can mark an order "paid".
///         4. A successful payment marks the invoice Paid and emits a
///            receipt event (invoice id, payer, payee, amount, timestamp).
///         Expired invoices cannot be paid. The creator can cancel an
///         unpaid invoice. Paid invoices are final on-chain; the dispute
///         stance is documented in the README.
contract InvoicePayments {
    enum Status {
        Open,
        Paid,
        Cancelled
    }

    struct Invoice {
        address payee;
        uint256 amount;
        string memo;
        uint64 expiry;
        Status status;
        address payer;
        uint64 paidAt;
    }

    /// @notice Longest lifetime an invoice may have (90 days).
    uint64 public constant MAX_INVOICE_LIFETIME = 90 days;

    IERC20Transfer public immutable token;
    PayeeRegistry public immutable registry;

    uint256 public nextInvoiceId = 1;
    mapping(uint256 => Invoice) private _invoices;

    event InvoiceCreated(
        uint256 indexed invoiceId, address indexed payee, uint256 amount, uint64 expiry, string memo
    );
    /// @notice The payment receipt: everything a payer or auditor needs to
    ///         verify a settled invoice from logs alone.
    event InvoicePaid(
        uint256 indexed invoiceId,
        address indexed payer,
        address indexed payee,
        uint256 amount,
        uint256 timestamp
    );
    event InvoiceCancelled(uint256 indexed invoiceId, address indexed payee);

    error InvalidAmount();
    error InvalidExpiry();
    error InvoiceNotFound(uint256 invoiceId);
    error InvoiceNotOpen(uint256 invoiceId, Status status);
    error InvoiceExpired(uint256 invoiceId, uint64 expiry);
    error PayeeNotRegistered(address payee);
    error PayeeNameMismatch(uint256 invoiceId);
    error NotInvoiceCreator(uint256 invoiceId, address caller);
    error TransferFailed();

    constructor(address token_, address registry_) {
        token = IERC20Transfer(token_);
        registry = PayeeRegistry(registry_);
    }

    /// @notice Create an invoice payable to the caller for exactly `amount`
    ///         of tUSD8, expiring at `expiry` (unix seconds).
    /// @return invoiceId The id of the new invoice.
    function createInvoice(uint256 amount, string calldata memo, uint64 expiry)
        external
        returns (uint256 invoiceId)
    {
        if (amount == 0) revert InvalidAmount();
        if (expiry <= block.timestamp || expiry > block.timestamp + MAX_INVOICE_LIFETIME) {
            revert InvalidExpiry();
        }

        invoiceId = nextInvoiceId++;
        Invoice storage inv = _invoices[invoiceId];
        inv.payee = msg.sender;
        inv.amount = amount;
        inv.memo = memo;
        inv.expiry = expiry;
        inv.status = Status.Open;

        emit InvoiceCreated(invoiceId, msg.sender, amount, expiry, memo);
    }

    /// @notice Pay invoice `invoiceId` in full. The payer must pass the name
    ///         they expect the payee to be registered under; the payment
    ///         reverts if that name does not match the registry entry for
    ///         the invoice's payee address. Moves exactly the invoiced
    ///         amount from the payer to the payee (payer must have approved
    ///         this contract for at least that amount of tUSD8).
    function payInvoice(uint256 invoiceId, string calldata expectedPayeeName) external {
        Invoice storage inv = _invoices[invoiceId];
        if (inv.payee == address(0)) revert InvoiceNotFound(invoiceId);
        if (inv.status != Status.Open) revert InvoiceNotOpen(invoiceId, inv.status);
        if (block.timestamp > inv.expiry) revert InvoiceExpired(invoiceId, inv.expiry);

        // Confirmation of Payee: the name the payer expects must be the name
        // the payee actually registered for this address.
        string memory registeredName = registry.nameOf(inv.payee);
        if (bytes(registeredName).length == 0) revert PayeeNotRegistered(inv.payee);
        if (keccak256(bytes(registeredName)) != keccak256(bytes(expectedPayeeName))) {
            revert PayeeNameMismatch(invoiceId);
        }

        // Effects before the external call; the amount comes from the
        // invoice itself, never from the caller, so it is exact by
        // construction.
        inv.status = Status.Paid;
        inv.payer = msg.sender;
        inv.paidAt = uint64(block.timestamp);

        if (!_transferFrom(msg.sender, inv.payee, inv.amount)) revert TransferFailed();

        emit InvoicePaid(invoiceId, msg.sender, inv.payee, inv.amount, block.timestamp);
    }

    /// @notice Cancel an unpaid invoice. Only its creator can cancel, and
    ///         only while it is still Open (an expired unpaid invoice is
    ///         the main case; cancelling earlier is harmless).
    function cancelInvoice(uint256 invoiceId) external {
        Invoice storage inv = _invoices[invoiceId];
        if (inv.payee == address(0)) revert InvoiceNotFound(invoiceId);
        if (msg.sender != inv.payee) revert NotInvoiceCreator(invoiceId, msg.sender);
        if (inv.status != Status.Open) revert InvoiceNotOpen(invoiceId, inv.status);

        inv.status = Status.Cancelled;
        emit InvoiceCancelled(invoiceId, inv.payee);
    }

    /// @notice Full invoice record by id.
    function getInvoice(uint256 invoiceId) external view returns (Invoice memory) {
        Invoice memory inv = _invoices[invoiceId];
        if (inv.payee == address(0)) revert InvoiceNotFound(invoiceId);
        return inv;
    }

    /// @dev transferFrom that also tolerates tokens returning no bool.
    function _transferFrom(address from, address to, uint256 amount) internal returns (bool) {
        (bool ok, bytes memory data) =
            address(token).call(abi.encodeCall(IERC20Transfer.transferFrom, (from, to, amount)));
        return ok && (data.length == 0 || abi.decode(data, (bool)));
    }
}
