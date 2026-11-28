# PayGuard Invoice

Exact-amount tUSD8 invoice payments on the Aevum testnet with
**Confirmation of Payee** — built for the Aevum Builder Challenge #1 (QDay).

I built PayGuard because the most common way people lose money in crypto
payments is also the most boring one: paying the wrong person, or paying the
wrong amount, with no way back. PayGuard attacks both mistakes in the
contract itself, before any token moves.

## What it does

1. **A payee registers a name.** `PayeeRegistry` is an on-chain name →
   address book (the challenge's ERC-8004 registry is still in internal
   testing, so the brief sanctions keeping the mapping in your own contract).
   One name per address, one address per name — a name owned by somebody
   else can never be taken over, and names must be 3–24 chars of lowercase
   letters/digits with `.` `-` `_` separators (no leading/trailing
   separators, a classic look-alike trick).
2. **The payee creates an invoice** in `InvoicePayments`: an exact tUSD8
   amount, a memo/reference, and an expiry (max 90 days).
3. **The payer confirms the payee before paying.** To pay, the payer must
   state the payee name they expect. The contract checks it against the
   name registered for the invoice's payee address and reverts on any
   mismatch — Confirmation of Payee, enforced on-chain instead of as a UI
   hint.
4. **The amount is exact by construction.** The payment function takes no
   amount parameter at all: the contract moves exactly the invoiced amount
   via `transferFrom`. Underpaying and overpaying are both impossible.
5. **Every payment leaves a receipt.** A successful payment marks the
   invoice `Paid` and emits an `InvoicePaid` event (invoice id, payer,
   payee, amount, timestamp) that anyone can verify from logs alone.

Expired invoices cannot be paid. The creator can cancel an unpaid invoice.
Invoice ids, statuses, payer and payment time are all readable on-chain via
`getInvoice(id)`.

## Why this is not the starter template

The official starter kit's checkout lets the caller choose the payment
amount — its own docs warn that paying 0.000001 tUSD8 can mark an order as
paid, and that you should never trust `isPaid` without comparing amounts.
PayGuard removes that entire class of bug: there is no caller-chosen amount
anywhere in the payment path, and the paid flag can only be set by a
transfer of the full invoiced amount to the registered payee, after the
payer has confirmed the payee's registered name.

## Dispute stance

Payments are final on-chain: a `Paid` invoice cannot be clawed back by the
contract, by the payee, or by me. That is deliberate — a payment rail that
can reverse settled invoices reintroduces the counterparty risk the receipt
event exists to remove. The controls live *before* settlement instead:
exact amount, payee-name confirmation, invoice expiry, and cancellation of
unpaid invoices. If a payer pays the wrong invoice, recovery is a new
payment from the payee (who is identifiable by their registered name and
address, and whose receipt is public), not a contract-level reversal.

## Live deployment (Aevum testnet, chain 44005)

| Contract | Address |
|---|---|
| PayeeRegistry | `0xf8901Ea43fec2c2c41e0514DF34b558218C9E21d` |
| InvoicePayments | `0xd8AC02330D68eEEC558E65b5275e9e0d23B8Fdd9` |
| tUSD8 (real testnet token) | `0x456569838f1d43009A91ebA4263147Afd7233483` |

Explorer: https://explorer-test.qday.info

Deploy transactions:

- PayeeRegistry: `0x2e66ea2abcb47517355fa63aa6196494f61a3c3417aeb19d01d86643a1d2e396`
- InvoicePayments: `0xab2595d5d9369bdc9deff8b9c22e5716239fb7dfe88af45ef73322d033164cc2`

Live end-to-end run (one wallet playing both roles for the demo; invoice #1,
1 tUSD8, memo `LIVE-DEMO-001`, now `Paid` on-chain):

| Step | Tx |
|---|---|
| Register name `payguard-demo` | `0x101939aef4ff29f832bfb65e567858731a52d5c2eca502644eb38972b4e12604` |
| Create invoice | `0xd5e0ccb6666bb34d51868524e2f81fb540298b92004611958a69855b5d30169e` |
| Approve tUSD8 | `0x9bcbff24786667a8567b1ebda99e2a1d65d98302f1a9793749d7f4c7a26bebae` |
| Pay invoice (receipt event emitted) | `0x496d01ab0a7b8d3227780c04e755ea48e6a6df4ddeb114721e77abaafdc78983` |

The same flow was also exercised end-to-end on a local fork of the real
testnet before the live run (real tUSD8 state, fork block 4,313,174).

## Running it

Prerequisites: Foundry, a wallet with tQDAY (gas) and tUSD8 on Aevum
testnet. Aevum is a **Shanghai** EVM — this project pins
`evm_version = "shanghai"` and all deployments/broadcasts use **legacy
(type-0) transactions** (`--legacy`); Cancun opcodes revert on this chain.

Tests (16, all passing — mock tUSD8 with identical transferFrom semantics,
so the suite is deterministic without a fork):

```bash
forge test
```

Deploy:

```bash
export PRIVATE_KEY=...   # deployer key, testnet only
forge script script/Deploy.s.sol --rpc-url aevum_testnet \
  --broadcast --legacy --private-key $PRIVATE_KEY
```

Full flow (register → create → confirm → pay → verify), see `USAGE.md`:

```bash
REGISTRY_ADDRESS=... INVOICES_ADDRESS=... \
TUSD8_ADDRESS=0x456569838f1d43009A91ebA4263147Afd7233483 \
PAYEE_NAME=your-name AMOUNT=1000000 \
forge script script/RunFlow.s.sol --rpc-url aevum_testnet \
  --broadcast --legacy --private-key $PRIVATE_KEY
```

## Layout

- `src/PayeeRegistry.sol` — the name → address registry (Confirmation of Payee data)
- `src/InvoicePayments.sol` — invoices, exact-amount payment, receipts, cancel
- `script/Deploy.s.sol` — deployment
- `script/RunFlow.s.sol` — the end-to-end payer/payee flow
- `test/PayGuard.t.sol` — happy path, name-mismatch revert, exact-amount
  proof, expired/double-pay reverts, cancel paths, registry squatting guard
- `test/MockTUSD8.sol` — 6-decimal ERC-20 stand-in used by the tests

## License

MIT
