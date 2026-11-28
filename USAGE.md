# USAGE — running the PayGuard flow

The flow has two roles. In real use they are different wallets; for a demo
one wallet can play both (that is how the live testnet run in the README was
done).

**Payee (merchant)**
1. Register your payee name once: `PayeeRegistry.register("your-name")`.
2. Per sale: `InvoicePayments.createInvoice(amount, memo, expiry)` —
   `amount` in tUSD8 base units (6 decimals; 1 tUSD8 = `1000000`), `expiry`
   a unix timestamp. Share the returned invoice id and your registered name
   with the payer.

**Payer**
1. Look up the payee: `PayeeRegistry.nameOf(payeeAddress)` — check the name
   is the one you expect *before* approving anything.
2. Approve the exact invoice amount: `tUSD8.approve(invoicePayments, amount)`.
3. Pay with confirmation: `InvoicePayments.payInvoice(invoiceId, "payee-name")`.
   The payment reverts if the name does not match the registry entry for
   the invoice's payee, if the invoice expired, or if it was already paid
   or cancelled. On success you get the `InvoicePaid` receipt event.

**One-command demo** (`script/RunFlow.s.sol`) — runs register → create →
approve → pay → verify with a single key:

```bash
REGISTRY_ADDRESS=0xf8901Ea43fec2c2c41e0514DF34b558218C9E21d \
INVOICES_ADDRESS=0xd8AC02330D68eEEC558E65b5275e9e0d23B8Fdd9 \
TUSD8_ADDRESS=0x456569838f1d43009A91ebA4263147Afd7233483 \
PAYEE_NAME=payguard-demo AMOUNT=1000000 MEMO=LIVE-DEMO-001 \
forge script script/RunFlow.s.sol --rpc-url aevum_testnet \
  --broadcast --legacy --sender <YOUR_ADDRESS> --private-key $PRIVATE_KEY
```

Optional env: `MEMO` (default `DEMO-001`), `LIFETIME` seconds (default
86400). Always pass `--legacy` — Aevum testnet is a Shanghai EVM and
rejects Cancun-era transaction/opcode behaviour.
