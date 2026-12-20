import Foundation

// ZIP-321 payment request: zcash:<address>?amount=<ZEC>&memo=<base64url>&message=<text>
// https://zips.z.cash/zip-0321
enum MerchantInvoiceUri {
    static let scheme = "zcash"

    static func uri(address: String, amount: Decimal, memo: String?, message: String?) -> String {
        var params = ["amount=\(format(amount: amount))"]

        if let memo, !memo.isEmpty {
            params.append("memo=\(base64Url(Data(memo.utf8)))")
        }

        if let message = message?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty {
            params.append("message=\(percentEncode(message))")
        }

        return "\(scheme):\(address)?" + params.joined(separator: "&")
    }

    // ZIP-321 amounts are decimal ZEC with at most 8 fractional digits, no grouping, no exponent
    static func format(amount: Decimal) -> String {
        var value = amount
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 8, .down)

        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 8
        formatter.minimumIntegerDigits = 1
        return formatter.string(from: rounded as NSDecimalNumber) ?? "0"
    }

    // RFC 4648 §5 base64url, without "=" padding, as ZIP-321 requires for memos
    static func base64Url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decodeBase64Url(_ string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 {
            base64.append("=")
        }
        return Data(base64Encoded: base64)
    }

    // ZIP-321 qchar: unreserved / pct-encoded / allowed-delims ("!$'()*+,;" ":" "@"); we encode everything else
    static func percentEncode(_ string: String) -> String {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0) ... Unicode.Scalar(127)))
        allowed.insert(charactersIn: "-._~!$'()*,;:@") // "+" is escaped: many parsers read it as a space
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }
}
