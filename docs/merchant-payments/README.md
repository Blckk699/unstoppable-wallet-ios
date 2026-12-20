# Merchant payments (Zcash, shielded)

Accept ZEC at a counter or online straight from Unstoppable Wallet: type an amount, show the QR, and the wallet marks the invoice **Paid** when the shielded payment lands. You don't need a server, a payment processor or a block explorer. Matching runs on the notes your own wallet decrypts.

Built for **Zcash Build Weekend**, *Unstoppable Open-Source Challenge*, idea #3 ("tools for businesses to accept ZEC, generate invoices and manage payments"), by **syst.m**. Also from syst.m: [ZPass](https://github.com/Blckk699/zpass).

## What it does

| Step | What the merchant sees |
| --- | --- |
| 1. Zcash wallet → **Accept Payment** | Today's takings and every invoice: waiting, paid, underpaid, expired |
| 2. **New Invoice** | A point-of-sale keypad for the ZEC amount (≈ fiat in your base currency), an optional note, and an expiry of 15, 30 or 60 min |
| 3. Invoice screen | A large QR code with a ZIP-321 payment request, Copy and Share actions, and a live status with a countdown |
| 4. Customer pays | Status changes to **Paid** with the block height, the time and the transaction id. A payment that is too small shows **Underpaid** and the amount received |

### How it works

- **Invoice.** Each invoice gets a 6-character id (no 0/O/1/I, so you can read it aloud) and a **fresh Orchard-only diversified address** of the wallet. Every payment still lands in the same account, but two customers can't link their payments through a shared address.
- **ZIP-321 request.** The QR holds `zcash:<orchard UA>?amount=<ZEC>&memo=<base64url("INV-<id> <note>")>&message=<note>`. The memo is RFC 4648 §5 base64url without padding, as ZIP-321 specifies. The amount is plain decimal with at most 8 fractional digits. Any ZIP-321 wallet (Zashi, Ywallet, zcashd/zallet `z_sendmany` via a parser) fills in the amount and the memo.
- **Matching.** The service listens to the Zcash adapter's transaction stream: the SDK scans incoming shielded notes and decrypts their memos. An incoming transfer belongs to invoice `X` when its memo is `INV-X`, alone or followed by a space. Every transfer tagged with that id counts toward the invoice, so a customer can top up an underpayment.
  - total ≥ amount and mined → **Paid**
  - total < amount → **Underpaid** (shows what was received)
  - not mined yet → **Seen** (on testnet the SDK reported the incoming note from the mempool right after broadcast, so the invoice showed Payment seen first and turned Paid once the block was scanned)
  - nothing received before the expiry → **Expired**. A late payment still marks the invoice Paid, because money is never ignored.
- **Storage.** Invoices are stored in a small JSON file per wallet and network in Application Support, with file protection `complete`. It holds amounts, memos, the receive address and payment references. No keys are stored.

Code: `packages/WalletCore/Sources/WalletCore/Modules/MerchantPayments/`. The entry point is on `ZcashWalletTokenView`.

## Run it on Zcash testnet

The app already has a testnet switch, `TestNetManager`. When it is on, `ZcashAdapter` uses `ZcashNetworkBuilder.network(for: .testnet)` and the `testnet.zec.rocks:443` lightwalletd.

1. Build the **Development** scheme for a simulator.
2. Turn on testnet in one of two ways:
   - in the app, under Settings → the debug section → **TestNet Enabled**;
   - or before launch, from the terminal:
     ```sh
     xcrun simctl spawn booted defaults write io.horizontalsystems.bank-wallet.dev test-net-enabled -bool YES
     ```
     (use your build's bundle id)
3. Create a **new** wallet, enable Zcash, and wait for it to sync.
4. Open Zcash → **Accept Payment** → **New Invoice**, enter `0.001`, and pay the QR from any testnet wallet (TAZ).

Mainnet works the same way. Switch testnet off and use real ZEC.

## Tests

`Unstoppable/Tests/MerchantInvoiceTests.swift` (Swift Testing, in the `AppTests` target) covers:

- ZIP-321 URI: the address, amount formatting (trailing zeros, 8-digit truncation), base64url without padding, and percent-encoding of the message
- memo construction within 512 bytes, and the invoice id alphabet
- matching: exact, over, under, top-up, wrong or partial-prefix memo, unmined (Seen), failed transfer, expiry, late payment
- the storage round-trip

## Status: what was verified

Verified live on 20 Dec 2026, in the full app built from this branch (Development scheme, iPhone 18 Pro simulator, iOS 27.2) on Zcash **testnet** (`testnet.zec.rocks:443`):

- **Full app build** of the Development scheme, and the `AppTests` target: on a fresh simulator every test passes, including the 27 merchant test cases in `MerchantInvoiceTests.swift` (17 test functions, some parameterized). The merchant tests also pass in later runs. With TestNet Enabled left on in the simulator, 18 of the app's existing EVM URI parser tests (`Erc681PaymentParserTests`, `AddressUriParserBaselineTests`) fail with `invalidBlockchainType`. They don't touch this feature, and they passed in the run before testnet was switched on.
- **Fresh test wallet**: TestNet Enabled in the debug settings, new wallet, Zcash enabled. No seed was imported.
- **Invoice**: 0.002 TAZ with the note "Flat white". The invoice got a real Orchard-only testnet address (`utest1…`) from the wallet, and the copied URI was a valid ZIP-321 request.
- **Live payment**: the URI was paid once from a separate testnet wallet (zcashd `z_sendmany` from the ZIP-321 fields), txid `5029b01d95f55d714e8ddad6880a697aa51af4724c7b8fab9b323351c13f5bfa`.
  - as soon as the transaction was broadcast (well under a minute), the invoice showed **Payment seen** with the right amount and txid;
  - after the next block it showed **Paid** (block 4766318), moved to History, and "Received today" became 0.002;
  - the wallet's own transaction screen shows the same transfer with the memo `INV-X6RKHK Flat white`.
- **Expiry**: an unpaid 15-minute invoice counted down and turned **Expired** at its deadline.
- **EN and RU** UI.

Bugs found by the live run and fixed on this branch: invoice rows didn't open (a tap on the row's spacer did nothing), Back after creating an invoice could leave the list unable to open invoices, amounts ignored the locale (`0.002` instead of `0,002` in Russian), "1 paid invoices", and a countdown that stepped by 5 seconds.

Only in unit tests, not live: **Underpaid** and top-ups, several transfers to one invoice, a failed transfer, and a late payment after expiry. Mainnet was not tried.

The app shows testnet coins as "ZEC" with a fiat value, because it uses the mainnet coin's metadata. That is existing app behaviour, not part of this feature.

## Screenshots

Real app, testnet, iPhone 18 Pro simulator.

| | EN | RU |
| --- | --- | --- |
| Zcash wallet with the Accept Payment row | ![](en-wallet.png) | ![](ru-wallet.png) |
| POS keypad | ![](en-new.png) | ![](ru-new.png) |
| Waiting for payment | ![](en-pending.png) | ![](ru-pending.png) |
| Payment seen (mempool) | ![](en-seen.png) | |
| Paid | ![](en-paid.png) | ![](ru-paid.png) |
| Invoices + today's total | ![](en-list.png) | ![](ru-list.png) |
| Expired | ![](en-expired.png) | |
| Wallet transaction with the invoice memo | ![](en-tx.png) | |
