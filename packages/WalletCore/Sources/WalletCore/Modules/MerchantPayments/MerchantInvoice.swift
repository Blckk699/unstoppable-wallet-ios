import Foundation

// A merchant invoice for a shielded Zcash payment.
// The payer's wallet reads the ZIP-321 URI, so the invoice memo travels inside the encrypted note
// and the merchant wallet can match the payment without any server.
struct MerchantInvoice: Codable, Equatable, Identifiable {
    let id: String
    let amount: Decimal
    let note: String?
    let address: String
    let createdAt: Date
    let expiresAt: Date

    var payment: Payment?

    var memo: String {
        Self.memo(id: id, note: note)
    }

    var uri: String {
        MerchantInvoiceUri.uri(address: address, amount: amount, memo: memo, message: note)
    }

    func status(now: Date) -> Status {
        if let payment {
            if !payment.mined {
                return .seen(payment)
            }
            return payment.amount >= amount ? .paid(payment) : .underpaid(payment)
        }
        return now >= expiresAt ? .expired : .pending
    }
}

extension MerchantInvoice {
    static let memoPrefix = "INV-"
    static let maxMemoBytes = 512

    static func memo(id: String, note: String?) -> String {
        let base = memoPrefix + id
        guard let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else {
            return base
        }

        // keep the whole memo inside the 512-byte Zcash memo, cutting the note on a character boundary
        var result = base + " " + note
        while result.utf8.count > maxMemoBytes {
            result.removeLast()
        }
        return result
    }

    // short, unambiguous, upper-case id: no 0/O or 1/I so it can be read aloud at the counter
    static func newId(length: Int = 6) -> String {
        let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
        var generator = SystemRandomNumberGenerator()
        return String((0 ..< length).map { _ in alphabet.randomElement(using: &generator)! })
    }

    struct Payment: Codable, Equatable {
        let transactionHashes: [String]
        let amount: Decimal
        let blockHeight: Int?
        let date: Date

        var mined: Bool {
            blockHeight != nil
        }
    }

    enum Status: Equatable {
        case pending
        case seen(Payment)
        case paid(Payment)
        case underpaid(Payment)
        case expired

        var isOpen: Bool {
            switch self {
            case .pending, .seen: return true
            default: return false
            }
        }
    }
}

// An incoming shielded transfer, as the merchant wallet sees it after decrypting the note.
struct MerchantIncomingTransfer: Equatable {
    let transactionHash: String
    let amount: Decimal
    let memo: String?
    let blockHeight: Int?
    let date: Date
    let failed: Bool

    init(transactionHash: String, amount: Decimal, memo: String?, blockHeight: Int?, date: Date, failed: Bool = false) {
        self.transactionHash = transactionHash
        self.amount = amount
        self.memo = memo
        self.blockHeight = blockHeight
        self.date = date
        self.failed = failed
    }
}

enum MerchantInvoiceMatcher {
    // A transfer belongs to an invoice when its memo is the invoice tag, alone or followed by a space.
    // "INV-ABC123" matches invoice ABC123; "INV-ABC1234" does not.
    static func matches(memo: String?, invoiceId: String) -> Bool {
        guard let memo = memo?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        let tag = MerchantInvoice.memoPrefix + invoiceId
        guard memo.uppercased().hasPrefix(tag.uppercased()) else {
            return false
        }
        let rest = memo.dropFirst(tag.count)
        return rest.isEmpty || rest.first?.isWhitespace == true
    }

    // Sums every transfer tagged with the invoice: a customer can top up an underpayment with a second transfer.
    static func payment(invoice: MerchantInvoice, transfers: [MerchantIncomingTransfer]) -> MerchantInvoice.Payment? {
        let matched = transfers
            .filter { !$0.failed && matches(memo: $0.memo, invoiceId: invoice.id) }
            .sorted { $0.date < $1.date }

        guard let last = matched.last else {
            return nil
        }

        let allMined = matched.allSatisfy { $0.blockHeight != nil }
        return MerchantInvoice.Payment(
            transactionHashes: matched.map(\.transactionHash),
            amount: matched.reduce(Decimal.zero) { $0 + $1.amount },
            blockHeight: allMined ? matched.compactMap(\.blockHeight).max() : nil,
            date: last.date
        )
    }
}
