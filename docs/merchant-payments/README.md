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
  - not mined yet → **Seen** (the light-client SDK usually reports incoming notes only once they're mined, so in practice an invoice goes straight to Paid)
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

- **Verified:** the invoice, ZIP-321 and matching logic. All 17 tests pass (`swift test` on the same sources). The URI was also checked against an independent ZIP-321 parser (ZPass's `parseZip321`), which decodes the address, amount and memo back exactly.
- **Verified:** the SwiftUI screens and the service type-check against the iOS 17 simulator SDK, using stand-ins for the app's theme components and adapter API.
- **Not yet verified:** a full app build and a live testnet payment. Resolving this project's ~50 packages and binary artifacts (Zcash, Monero and Reown xcframeworks) took more than the free disk on the dev machine during the hackathon, so the full Xcode build didn't run. Build the **Development** scheme with about 15 GB free to try it end to end.

## Screenshots (preview harness)

These come from a preview harness: the real `MerchantInvoicesView`, `MerchantNewInvoiceView` and `MerchantInvoiceView` code, rendered in the iPhone simulator with sample invoices. The app's theme components are replaced by look-alike stand-ins, so fonts and spacing differ slightly from the shipped app. The QR codes encode a placeholder address.

| | EN | RU |
| --- | --- | --- |
| Invoices + today's total | ![](en-list.png) | ![](ru-list.png) |
| POS keypad | ![](en-new.png) | ![](ru-new.png) |
| Waiting for payment | ![](en-pending.png) | ![](ru-pending.png) |
| Paid | ![](en-paid.png) | ![](ru-paid.png) |
| Underpaid | ![](en-under.png) | ![](ru-under.png) |
