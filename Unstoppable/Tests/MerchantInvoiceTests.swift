import Foundation
import Testing
@testable import WalletCore

struct MerchantInvoiceUriTests {
    private let address = "utest1qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq"

    @Test(arguments: [
        ("0.003", "0.003"),
        ("1", "1"),
        ("1.50", "1.5"),
        ("0.00000001", "0.00000001"),
        ("0.123456789", "0.12345678"),
        ("21000000", "21000000"),
    ])
    func amountFormatting(input: String, expected: String) throws {
        let amount = try #require(Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")))
        #expect(MerchantInvoiceUri.format(amount: amount) == expected)
    }

    @Test func uriCarriesAddressAmountAndBase64UrlMemo() throws {
        let uri = MerchantInvoiceUri.uri(address: address, amount: Decimal(string: "0.003")!, memo: "INV-ABC234", message: nil)
        #expect(uri == "zcash:\(address)?amount=0.003&memo=SU5WLUFCQzIzNA")

        let components = try #require(URLComponents(string: uri))
        #expect(components.scheme == "zcash")
        #expect(components.path == address)
        let memo = try #require(components.queryItems?.first { $0.name == "memo" }?.value)
        #expect(!memo.contains("="))
        #expect(MerchantInvoiceUri.decodeBase64Url(memo).flatMap { String(data: $0, encoding: .utf8) } == "INV-ABC234")
    }

    @Test func memoUsesUrlSafeAlphabetWithoutPadding() {
        // bytes chosen so standard base64 would contain "+", "/" and "="
        let encoded = MerchantInvoiceUri.base64Url(Data([0xFB, 0xFF, 0xBF, 0xFE]))
        #expect(encoded == "-_-__g")
        #expect(MerchantInvoiceUri.decodeBase64Url(encoded) == Data([0xFB, 0xFF, 0xBF, 0xFE]))
    }

    @Test func messageIsPercentEncoded() {
        let uri = MerchantInvoiceUri.uri(address: address, amount: 1, memo: nil, message: "Latte & cake + tip")
        #expect(uri.hasSuffix("?amount=1&message=Latte%20%26%20cake%20%2B%20tip"))
        #expect(!uri.contains("memo="))
    }

    @Test func invoiceMemoIncludesNoteAndFitsMemoField() {
        #expect(MerchantInvoice.memo(id: "ABC234", note: nil) == "INV-ABC234")
        #expect(MerchantInvoice.memo(id: "ABC234", note: "  table 4 ") == "INV-ABC234 table 4")
        let long = MerchantInvoice.memo(id: "ABC234", note: String(repeating: "ж", count: 400))
        #expect(long.utf8.count <= 512)
        #expect(long.hasPrefix("INV-ABC234 "))
    }

    @Test func newIdsAreShortAndUnambiguous() {
        for _ in 0 ..< 200 {
            let id = MerchantInvoice.newId()
            #expect(id.count == 6)
            #expect(id.allSatisfy { "23456789ABCDEFGHJKLMNPQRSTUVWXYZ".contains($0) })
        }
    }
}

struct MerchantInvoiceMatchingTests {
    private let created = Date(timeIntervalSince1970: 1_800_000_000)

    private var invoice: MerchantInvoice {
        MerchantInvoice(id: "ABC234", amount: Decimal(string: "0.003")!, note: "coffee", address: "utest1x", createdAt: created, expiresAt: created.addingTimeInterval(1800))
    }

    private func transfer(_ amount: String, memo: String?, height: Int? = 3_100_000, hash: String = "aa", failed: Bool = false) -> MerchantIncomingTransfer {
        MerchantIncomingTransfer(transactionHash: hash, amount: Decimal(string: amount)!, memo: memo, blockHeight: height, date: created.addingTimeInterval(60), failed: failed)
    }

    private func status(_ transfers: [MerchantIncomingTransfer], now: Date? = nil) -> MerchantInvoice.Status {
        var invoice = invoice
        invoice.payment = MerchantInvoiceMatcher.payment(invoice: invoice, transfers: transfers)
        return invoice.status(now: now ?? created.addingTimeInterval(120))
    }

    @Test func exactAmountIsPaid() {
        guard case let .paid(payment) = status([transfer("0.003", memo: "INV-ABC234 coffee")]) else {
            Issue.record("expected paid"); return
        }
        #expect(payment.blockHeight == 3_100_000)
        #expect(payment.transactionHashes == ["aa"])
    }

    @Test func overpaymentIsPaid() {
        guard case let .paid(payment) = status([transfer("0.01", memo: "INV-ABC234")]) else {
            Issue.record("expected paid"); return
        }
        #expect(payment.amount == Decimal(string: "0.01"))
    }

    @Test func underpaymentReportsReceivedAmount() {
        guard case let .underpaid(payment) = status([transfer("0.001", memo: "INV-ABC234")]) else {
            Issue.record("expected underpaid"); return
        }
        #expect(payment.amount == Decimal(string: "0.001"))
    }

    @Test func topUpAfterUnderpaymentCompletesInvoice() {
        let transfers = [transfer("0.001", memo: "INV-ABC234", hash: "aa"), transfer("0.002", memo: "INV-ABC234", height: 3_100_005, hash: "bb")]
        guard case let .paid(payment) = status(transfers) else {
            Issue.record("expected paid"); return
        }
        #expect(payment.blockHeight == 3_100_005)
        #expect(payment.transactionHashes == ["aa", "bb"])
    }

    @Test(arguments: [nil, "", "INV-ABC2345", "INV-XYZ999", "hello INV-ABC234", "INVABC234"])
    func wrongMemoDoesNotMatch(memo: String?) {
        #expect(status([transfer("0.003", memo: memo)]) == .pending)
    }

    @Test func memoMatchIgnoresCase() {
        #expect(MerchantInvoiceMatcher.matches(memo: "inv-abc234", invoiceId: "ABC234"))
    }

    @Test func unminedTransferIsSeen() {
        guard case .seen = status([transfer("0.003", memo: "INV-ABC234", height: nil)]) else {
            Issue.record("expected seen"); return
        }
    }

    @Test func failedTransferIsIgnored() {
        #expect(status([transfer("0.003", memo: "INV-ABC234", failed: true)]) == .pending)
    }

    @Test func unpaidInvoiceExpires() {
        #expect(status([], now: created.addingTimeInterval(1799)) == .pending)
        #expect(status([], now: created.addingTimeInterval(1800)) == .expired)
    }

    @Test func latePaymentStillCounts() {
        guard case .paid = status([transfer("0.003", memo: "INV-ABC234")], now: created.addingTimeInterval(7200)) else {
            Issue.record("expected paid"); return
        }
    }

    @Test func storageRoundTrips() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = MerchantInvoiceStorage(accountId: "acc-1", network: "testnet", directory: directory)
        var paid = invoice
        paid.payment = MerchantInvoiceMatcher.payment(invoice: paid, transfers: [transfer("0.003", memo: "INV-ABC234")])
        try storage.save([paid])
        #expect(storage.load() == [paid])
    }
}
