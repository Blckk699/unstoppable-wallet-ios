import Foundation

// Invoices are small and local to one wallet: a Codable file in Application Support is enough.
// The file holds amounts, memos and the wallet's own receive address; no keys or seed material.
struct MerchantInvoiceStorage {
    private let fileUrl: URL

    init(accountId: String, network: String, directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("merchant-invoices", isDirectory: true)
        let safeId = accountId.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        fileUrl = base.appendingPathComponent("\(network)-\(safeId).json")
    }

    func load() -> [MerchantInvoice] {
        guard let data = try? Data(contentsOf: fileUrl) else {
            return []
        }
        return (try? Self.decoder.decode([MerchantInvoice].self, from: data)) ?? []
    }

    func save(_ invoices: [MerchantInvoice]) throws {
        try FileManager.default.createDirectory(at: fileUrl.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.encoder.encode(invoices)
        try data.write(to: fileUrl, options: [.atomic, .completeFileProtection])
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
