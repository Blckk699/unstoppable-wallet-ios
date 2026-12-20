import SwiftUI

// Point-of-sale style amount entry: a big amount, a keypad, an optional note and the expiry.
struct MerchantNewInvoiceView: View {
    @ObservedObject var service: MerchantPaymentsService
    let onCreate: (MerchantInvoice) -> Void

    @State private var amountText = ""
    @State private var note = ""
    @State private var expiry = MerchantPaymentsService.defaultExpiry
    @State private var creating = false
    @State private var errorText: String?
    @FocusState private var noteFocused: Bool

    private static let maxFractionDigits = 8

    private var amount: Decimal? {
        guard !amountText.isEmpty, let value = Decimal(string: amountText, locale: Locale(identifier: "en_US_POSIX")), value > 0 else {
            return nil
        }
        return value
    }

    var body: some View {
        ThemeView {
            BottomGradientWrapper {
                ScrollView {
                    VStack(spacing: .margin16) {
                        amountView
                        keypad
                        noteView
                        expiryView
                        if let errorText {
                            AlertCardView(.init(text: errorText, type: .critical, style: .inline))
                        }
                    }
                    .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
                }
                .scrollDismissesKeyboard(.interactively)
            } bottomContent: {
                Button(action: create) {
                    Text("merchant.new.create".localized)
                }
                .buttonStyle(PrimaryButtonStyle(style: .yellow))
                .disabled(amount == nil || creating)
            }
        }
        .navigationTitle("merchant.new.title".localized)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var amountView: some View {
        VStack(spacing: .margin4) {
            HStack(alignment: .firstTextBaseline, spacing: .margin8) {
                Text(amountText.isEmpty ? "0" : amountText)
                    .font(.manRopeFont(size: 44, weight: .semibold))
                    .foregroundColor(amountText.isEmpty ? .themeGray : .themeLeah)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .contentTransition(.numericText())
                Text(service.token.coin.code).textHeadline2(color: .themeGray)
            }
            ThemeText(amount.flatMap { MerchantPaymentsFormat.fiat($0, token: service.token) } ?? " ", style: .subhead)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, .margin12)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var keypad: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "⌫"]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: .margin8), count: 3), spacing: .margin8) {
            ForEach(keys, id: \.self) { key in
                Button(action: { tap(key: key) }) {
                    Group {
                        if key == "⌫" {
                            Image(systemName: "delete.left")
                                .font(.system(size: 20, weight: .medium))
                        } else {
                            Text(key).font(.manRopeFont(size: 24, weight: .medium))
                        }
                    }
                    .foregroundColor(.themeLeah)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Color.themeLawrence)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(KeypadButtonStyle())
                .accessibilityLabel(key == "⌫" ? "merchant.new.delete".localized : key)
            }
        }
        .sensoryFeedback(.selection, trigger: amountText)
    }

    @ViewBuilder private var noteView: some View {
        InputTextRow {
            InputTextView(placeholder: "merchant.new.note".localized, text: $note)
                .autocorrectionDisabled()
                .focused($noteFocused)
                .submitLabel(.done)
        }
    }

    @ViewBuilder private var expiryView: some View {
        VStack(alignment: .leading, spacing: .margin8) {
            ThemeText("merchant.new.expiry".localized, style: .subhead)
                .padding(.horizontal, .margin16)
            Picker("", selection: $expiry) {
                ForEach(MerchantPaymentsService.expiryOptions, id: \.self) { option in
                    Text(String(format: "merchant.new.expiry.minutes".localized, Int(option / 60))).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private func tap(key: String) {
        noteFocused = false
        errorText = nil
        withAnimation(.snappy(duration: 0.15)) {
            switch key {
            case "⌫":
                if !amountText.isEmpty { amountText.removeLast() }
            case ".":
                if !amountText.contains(".") { amountText = (amountText.isEmpty ? "0" : amountText) + "." }
            default:
                if let dot = amountText.firstIndex(of: "."), amountText[amountText.index(after: dot)...].count >= Self.maxFractionDigits {
                    return
                }
                if amountText == "0" { amountText = key } else if amountText.count < 16 { amountText += key }
            }
        }
    }

    private func create() {
        guard let amount, !creating else { return }
        creating = true
        Task {
            do {
                let invoice = try await service.createInvoice(amount: amount, note: note, expiry: expiry)
                await MainActor.run {
                    creating = false
                    onCreate(invoice)
                }
            } catch {
                await MainActor.run {
                    creating = false
                    errorText = "merchant.new.error".localized
                }
            }
        }
    }
}

private struct KeypadButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
