import SwiftUI

// Entry screen of "Accept payment": today's takings and every invoice, newest first.
struct MerchantInvoicesView: View {
    @StateObject private var service: MerchantPaymentsService
    @Environment(\.presentationMode) private var presentationMode

    // one path for both screens: the keypad is replaced by the invoice it created, so Back returns to the list
    @State private var path = NavigationPath()

    private enum Route: Hashable {
        case newInvoice
        case invoice(id: String)
    }

    init(wallet: Wallet, adapter: ZcashAdapter) {
        _service = StateObject(wrappedValue: MerchantPaymentsService.instance(wallet: wallet, adapter: adapter))
    }

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: .margin24) {
                            todayView

                            let invoices = service.sortedInvoices
                            if invoices.isEmpty {
                                ThemeText("merchant.list.empty".localized, style: .subhead)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, .margin32)
                                    .padding(.top, .margin32)
                            } else {
                                section(header: "merchant.list.open".localized, invoices: invoices.filter { $0.status(now: service.now).isOpen })
                                section(header: "merchant.list.done".localized, invoices: invoices.filter { !$0.status(now: service.now).isOpen })
                            }
                        }
                        .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
                    }
                    .refreshable {
                        service.refresh()
                    }
                } bottomContent: {
                    Button(action: { path.append(Route.newInvoice) }) {
                        Text("merchant.list.new".localized)
                    }
                    .buttonStyle(PrimaryButtonStyle(style: .yellow))
                }
            }
            .navigationTitle("merchant.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: { presentationMode.wrappedValue.dismiss() }) {
                        Image("close")
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .newInvoice:
                    MerchantNewInvoiceView(service: service) { invoice in
                        path.removeLast()
                        path.append(Route.invoice(id: invoice.id))
                    }
                case let .invoice(id):
                    MerchantInvoiceView(service: service, invoiceId: id)
                }
            }
        }
    }

    @ViewBuilder private var todayView: some View {
        VStack(spacing: .margin8) {
            ThemeText("merchant.list.today".localized, style: .subhead)
            Text(MerchantPaymentsFormat.coin(service.todayTotal, token: service.token))
                .font(.manRopeFont(size: 32, weight: .semibold))
                .foregroundColor(.themeLeah)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            if let fiat = MerchantPaymentsFormat.fiat(service.todayTotal, token: service.token) {
                ThemeText(fiat, style: .subhead)
            }
            ThemeText(String(format: "merchant.list.today.count".localized, service.todayPaidCount), style: .caption)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, .margin16)
    }

    @ViewBuilder private func section(header: String, invoices: [MerchantInvoice]) -> some View {
        if !invoices.isEmpty {
            ListSection(header: header) {
                ForEach(invoices) { invoice in
                    row(invoice: invoice)
                }
            }
            .themeListStyle(.bordered)
        }
    }

    @ViewBuilder private func row(invoice: MerchantInvoice) -> some View {
        let status = invoice.status(now: service.now)

        ClickableRow(action: { path.append(Route.invoice(id: invoice.id)) }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MerchantPaymentsFormat.coin(invoice.amount, token: service.token)).textBody()
                Text(invoice.note.map { "INV-\(invoice.id) · \($0)" } ?? "INV-\(invoice.id)")
                    .textSubhead2()
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(status.title).textSubhead1(color: status.color)
                Text(DateHelper.instance.formatTimeOnly(from: invoice.createdAt)).textSubhead2()
            }
        }
    }
}
