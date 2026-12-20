import Combine
import Foundation
import MarketKit
import RxSwift

// Keeps a wallet's invoices in step with the Zcash adapter's decrypted incoming transfers.
class MerchantPaymentsService: ObservableObject {
    static let expiryOptions: [TimeInterval] = [15 * 60, 30 * 60, 60 * 60]
    static let defaultExpiry: TimeInterval = 30 * 60
    private static let transferLimit = 500

    private static var services = [String: MerchantPaymentsService]()

    let wallet: Wallet
    private let adapter: ZcashAdapter
    private let storage: MerchantInvoiceStorage
    private let disposeBag = DisposeBag()
    private var timer: AnyCancellable?

    @Published private(set) var invoices: [MerchantInvoice]
    @Published private(set) var now = Date()
    @Published private(set) var lastBlockHeight: Int?

    // one service per wallet, so the list and an open invoice screen see the same state
    static func instance(wallet: Wallet, adapter: ZcashAdapter) -> MerchantPaymentsService {
        let key = "\(wallet.account.id)|\(ZcashAdapter.networkType == .mainnet ? "main" : "test")"
        if let service = services[key] {
            return service
        }
        let service = MerchantPaymentsService(wallet: wallet, adapter: adapter)
        services[key] = service
        return service
    }

    init(wallet: Wallet, adapter: ZcashAdapter, storage: MerchantInvoiceStorage? = nil) {
        self.wallet = wallet
        self.adapter = adapter
        self.storage = storage ?? MerchantInvoiceStorage(
            accountId: wallet.account.id,
            network: ZcashAdapter.networkType == .mainnet ? "mainnet" : "testnet"
        )
        invoices = self.storage.load()
        lastBlockHeight = adapter.lastBlockInfo?.height

        adapter.transactionsObservable(token: nil, filter: .incoming, address: nil)
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] _ in self?.refresh() })
            .disposed(by: disposeBag)

        adapter.lastBlockUpdatedObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in self?.lastBlockHeight = self?.adapter.lastBlockInfo?.height })
            .disposed(by: disposeBag)

        timer = Timer.publish(every: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] date in self?.now = date }

        refresh()
    }

    var sortedInvoices: [MerchantInvoice] {
        invoices.sorted { $0.createdAt > $1.createdAt }
    }

    func invoice(id: String) -> MerchantInvoice? {
        invoices.first { $0.id == id }
    }

    var todayTotal: Decimal {
        let calendar = Calendar.current
        return invoices.reduce(Decimal.zero) { total, invoice in
            guard case let .paid(payment) = invoice.status(now: now), calendar.isDateInToday(payment.date) else {
                return total
            }
            return total + payment.amount
        }
    }

    var todayPaidCount: Int {
        invoices.filter {
            if case let .paid(payment) = $0.status(now: now) { return Calendar.current.isDateInToday(payment.date) }
            return false
        }.count
    }

    var token: Token {
        wallet.token
    }

    func createInvoice(amount: Decimal, note: String?, expiry: TimeInterval) async throws -> MerchantInvoice {
        let address = try await receiveAddress()
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let createdAt = Date()

        var id = MerchantInvoice.newId()
        while invoices.contains(where: { $0.id == id }) {
            id = MerchantInvoice.newId()
        }

        let invoice = MerchantInvoice(
            id: id,
            amount: amount,
            note: trimmedNote?.isEmpty == false ? trimmedNote : nil,
            address: address,
            createdAt: createdAt,
            expiresAt: createdAt.addingTimeInterval(expiry)
        )

        await MainActor.run {
            invoices.append(invoice)
            persist()
        }
        return invoice
    }

    func delete(id: String) {
        invoices.removeAll { $0.id == id }
        persist()
    }

    func refresh() {
        adapter.transactionsSingle(paginationData: nil, token: nil, filter: .incoming, address: nil, limit: Self.transferLimit)
            .observeOn(MainScheduler.instance)
            .subscribe(onSuccess: { [weak self] records in
                self?.apply(transfers: records.compactMap(Self.transfer(record:)))
            })
            .disposed(by: disposeBag)
    }

    func apply(transfers: [MerchantIncomingTransfer]) {
        var changed = false
        invoices = invoices.map { invoice in
            var invoice = invoice
            let payment = MerchantInvoiceMatcher.payment(invoice: invoice, transfers: transfers)
            if payment != invoice.payment {
                invoice.payment = payment
                changed = true
            }
            return invoice
        }
        if changed {
            persist()
        }
    }

    private func persist() {
        try? storage.save(invoices)
    }

    // A fresh Orchard-only diversified address per invoice: payments still land in this account,
    // and two customers can't link their payments through a shared address.
    private func receiveAddress() async throws -> String {
        if let address = try? await adapter.getCustomUnifiedAddress() {
            return address.stringEncoded
        }
        if let address = adapter.uAddress {
            return address.stringEncoded
        }
        throw AppError.ZcashError.noReceiveAddress
    }

    static func transfer(record: TransactionRecord) -> MerchantIncomingTransfer? {
        guard let record = record as? BitcoinIncomingTransactionRecord else {
            return nil
        }
        return MerchantIncomingTransfer(
            transactionHash: record.transactionHash,
            amount: record.value.value,
            memo: record.memo,
            blockHeight: record.blockHeight,
            date: record.date,
            failed: record.failed
        )
    }
}
