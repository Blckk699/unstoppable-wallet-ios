import Foundation
import MarketKit
import SwiftUI

enum MerchantPaymentsFormat {
    static func coin(_ value: Decimal, token: Token) -> String {
        // locale-aware like the rest of the wallet; the URI keeps its own fixed "." format
        ValueFormatter.instance.formatFull(value: value, decimalCount: token.decimals, symbol: token.coin.code)
            ?? "\(MerchantInvoiceUri.format(amount: value)) \(token.coin.code)"
    }

    static func fiat(_ value: Decimal, token: Token) -> String? {
        let currency = Core.shared.currencyManager.baseCurrency
        guard let price = Core.shared.marketKit.coinPrice(coinUid: token.coin.uid, currencyCode: currency.code)?.value, price > 0 else {
            return nil
        }
        return ValueFormatter.instance.formatFull(currency: currency, value: value * price).map { "≈ \($0)" }
    }

    static func remaining(until date: Date, now: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(now)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

extension MerchantInvoice.Status {
    var title: String {
        switch self {
        case .pending: return "merchant.status.pending".localized
        case .seen: return "merchant.status.seen".localized
        case .paid: return "merchant.status.paid".localized
        case .underpaid: return "merchant.status.underpaid".localized
        case .expired: return "merchant.status.expired".localized
        }
    }

    var color: Color {
        switch self {
        case .pending, .seen: return .themeJacob
        case .paid: return .themeRemus
        case .underpaid: return .themeLucian
        case .expired: return .themeGray
        }
    }
}
