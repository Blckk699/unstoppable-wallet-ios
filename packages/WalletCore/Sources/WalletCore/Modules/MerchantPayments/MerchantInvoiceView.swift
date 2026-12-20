import SwiftUI

// The screen the merchant turns towards the customer: QR, amount, and a live status.
struct MerchantInvoiceView: View {
    @ObservedObject var service: MerchantPaymentsService
    let invoiceId: String

    private let qrSize: CGFloat = 240

    var body: some View {
        ThemeView {
            if let invoice = service.invoice(id: invoiceId) {
                content(invoice: invoice)
            } else {
                PlaceholderViewNew(icon: "sync_error_48", subtitle: "merchant.invoice.missing".localized)
            }
        }
        .navigationTitle("INV-\(invoiceId)")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func content(invoice: MerchantInvoice) -> some View {
        let status = invoice.status(now: service.now)

        ScrollView {
            VStack(spacing: .margin16) {
                statusBadge(status: status, invoice: invoice)

                ListSection {
                    VStack(spacing: .margin16) {
                        qrView(invoice: invoice, status: status)

                        VStack(spacing: .margin4) {
                            Text(MerchantPaymentsFormat.coin(invoice.amount, token: service.token))
                                .font(.manRopeFont(size: 28, weight: .semibold))
                                .foregroundColor(.themeLeah)
                            if let fiat = MerchantPaymentsFormat.fiat(invoice.amount, token: service.token) {
                                ThemeText(fiat, style: .subhead)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(EdgeInsets(top: .margin24, leading: .margin24, bottom: .margin24, trailing: .margin24))
                }

                ListSection {
                    infoRow(title: "merchant.invoice.memo".localized, value: invoice.memo)
                    if let note = invoice.note {
                        infoRow(title: "merchant.invoice.note".localized, value: note)
                    }
                    infoRow(title: "merchant.invoice.created".localized, value: DateHelper.instance.formatFullTime(from: invoice.createdAt))
                    if let payment = invoice.payment {
                        infoRow(title: "merchant.invoice.received".localized, value: MerchantPaymentsFormat.coin(payment.amount, token: service.token))
                        if let height = payment.blockHeight {
                            infoRow(title: "merchant.invoice.block".localized, value: "#\(height)")
                        }
                        infoRow(title: "merchant.invoice.paid_at".localized, value: DateHelper.instance.formatFullTime(from: payment.date))
                        if let hash = payment.transactionHashes.last {
                            infoRow(title: "merchant.invoice.tx".localized, value: "\(hash.prefix(10))…\(hash.suffix(6))", copy: hash)
                        }
                    }
                }

                HStack(spacing: .margin48) {
                    action(icon: "copy_24", title: "merchant.invoice.copy".localized) {
                        CopyHelper.copyAndNotify(value: invoice.uri)
                    }
                    action(icon: "share_1_24", title: "merchant.invoice.share".localized) {
                        Coordinator.shared.present { _ in
                            ActivityView(activityItems: [invoice.uri])
                        }
                    }
                }
                .padding(.top, .margin8)
            }
            .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
        }
        .refreshable {
            service.refresh()
        }
        .sensoryFeedback(.success, trigger: status.isPaid)
        .animation(.smooth, value: status)
    }

    @ViewBuilder private func statusBadge(status: MerchantInvoice.Status, invoice: MerchantInvoice) -> some View {
        HStack(spacing: .margin8) {
            Circle().fill(status.color).frame(width: 8, height: 8)
            Text(status.title).textSubhead1(color: status.color)
            switch status {
            case .pending:
                // the service ticks every 5 s for status changes; the countdown itself ticks every second
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("· " + MerchantPaymentsFormat.remaining(until: invoice.expiresAt, now: context.date))
                        .textSubhead1()
                        .monospacedDigit()
                }
            case let .underpaid(payment):
                Text("· " + MerchantPaymentsFormat.coin(payment.amount, token: service.token)).textSubhead1()
            default:
                EmptyView()
            }
        }
        .padding(.horizontal, .margin16)
        .padding(.vertical, .margin8)
        .background(status.color.opacity(0.12))
        .clipShape(Capsule())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func qrView(invoice: MerchantInvoice, status: MerchantInvoice.Status) -> some View {
        ZStack {
            if let uiImage = UIImage.qrCodeImage(qrCodeString: invoice.uri, size: qrSize) {
                Image(uiImage: uiImage)
                    .frame(width: qrSize, height: qrSize)
                    .padding(.margin8)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .opacity(status.isPaid ? 0.15 : 1)
                    .onTapGesture { CopyHelper.copyAndNotify(value: invoice.uri) }
            }

            if status.isPaid {
                VStack(spacing: .margin8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(Color.themeRemus)
                        .symbolEffect(.bounce, value: status.isPaid)
                    Text("merchant.status.paid".localized).textHeadline1(color: .themeRemus)
                }
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder private func infoRow(title: String, value: String, copy: String? = nil) -> some View {
        ListRow {
            Text(title).textSubhead2()
            Spacer()
            Text(value)
                .textSubhead1(color: .themeLeah)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let copy { CopyHelper.copyAndNotify(value: copy) }
        }
    }

    @ViewBuilder private func action(icon: String, title: String, perform: @escaping () -> Void) -> some View {
        VStack(spacing: .margin8) {
            Button(action: perform) {
                Image(icon).renderingMode(.template)
            }
            .buttonStyle(PrimaryCircleButtonStyle(style: .gray))
            Text(title).textSubhead1()
        }
    }
}

extension MerchantInvoice.Status {
    var isPaid: Bool {
        if case .paid = self { return true }
        return false
    }
}
