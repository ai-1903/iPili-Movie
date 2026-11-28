import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// 二维码登录 Medium Detent 弹窗：
/// - 不透明圆角矩形展示清晰二维码
/// - 下方显示剩余有效时间与「刷新二维码」
/// - 验证成功显示绿色 checkmark.circle.fill + 「登录成功」并自动收起；失败/过期显示红色 xmark.circle.fill + 「登录失败」及全宽「重新登录」按钮。
struct QRLoginSheetView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    let onSuccess: (AccountProfile) -> Void

    private enum Phase {
        case loading
        case active(url: URL, scanned: Bool)
        case succeeded(AccountProfile)
        case failed(String)
    }

    @State private var phase: Phase = .loading
    @State private var remainingSeconds: Int = 180
    @State private var attempt = UUID()

    private let ciContext = CIContext()

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    private var macBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("二维码登录")
                    .font(.title2.weight(.bold))
                Text("使用哔哩哔哩 App 扫码登录你的账户")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 16)

            Divider()

            VStack(spacing: 16) {
                switch phase {
                case .loading:
                    ProgressView("正在生成二维码...")
                        .frame(height: 224)

                case .active(let url, let scanned):
                    VStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.white)
                                .shadow(color: .black.opacity(0.08), radius: 8, y: 3)

                            if let qrImage = generateQRCode(from: url.absoluteString) {
                                qrImage
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(14)
                            } else {
                                Image(systemName: "qrcode")
                                    .font(.system(size: 64))
                                    .foregroundStyle(.black)
                            }
                        }
                        .frame(width: 200, height: 200)

                        if scanned {
                            Label("已扫描，请在哔哩哔哩 App 内确认", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                        } else {
                            Text("剩余有效时间 \(max(0, remainingSeconds)) 秒")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                case .succeeded:
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.green)
                        Text("登录成功")
                            .font(.title3.weight(.semibold))
                    }
                    .frame(height: 224)

                case .failed(let reason):
                    VStack(spacing: 12) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.red)
                        Text("登录失败")
                            .font(.title3.weight(.semibold))
                        Text(reason)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }
                    .frame(height: 224)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 22)

            Divider()

            HStack {
                switch phase {
                case .active:
                    Button("刷新二维码") {
                        attempt = UUID()
                    }
                case .failed:
                    Button("重新登录") {
                        attempt = UUID()
                    }
                    .buttonStyle(.borderedProminent)
                case .loading, .succeeded:
                    EmptyView()
                }

                Spacer()

                Button("取消", role: .cancel) {
                    services.account.cancelQRLogin()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: attempt) {
            await runQRLoop()
        }
        .onDisappear {
            services.account.cancelQRLogin()
        }
    }
    #endif

    private var iosBody: some View {
        VStack(spacing: 16) {
            HStack {
                Text("二维码登录")
                    .font(.headline)
                Spacer()
                Button {
                    services.account.cancelQRLogin()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            Spacer(minLength: 4)

            switch phase {
            case .loading:
                ProgressView("正在生成二维码...")
                    .frame(height: 210)

            case .active(let url, let scanned):
                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.white)
                            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)

                        if let qrImage = generateQRCode(from: url.absoluteString) {
                            qrImage
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .padding(14)
                        } else {
                            Image(systemName: "qrcode")
                                .font(.system(size: 64))
                                .foregroundStyle(.black)
                        }
                    }
                    .frame(width: 196, height: 196)

                    if scanned {
                        Label("已扫描，请在哔哩哔哩 App 内确认", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.blue)
                    } else {
                        Text("使用哔哩哔哩 App 扫码登录")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 14) {
                        Text("剩余有效时间 \(max(0, remainingSeconds)) 秒")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)

                        Button("刷新二维码") {
                            attempt = UUID()
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }

            case .succeeded:
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.green)
                    Text("登录成功")
                        .font(.title3.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)

            case .failed(let reason):
                VStack(spacing: 12) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.red)
                    Text("登录失败")
                        .font(.title3.weight(.semibold))
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }

            Spacer(minLength: 4)

            if case .failed = phase {
                Button {
                    attempt = UUID()
                } label: {
                    Text("重新登录")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        #if !os(macOS)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        #endif
        .task(id: attempt) {
            await runQRLoop()
        }
        .onDisappear {
            services.account.cancelQRLogin()
        }
    }

    private func runQRLoop() async {
        phase = .loading
        remainingSeconds = 180
        do {
            let challenge = try await services.account.beginQRLogin()
            let expiresAt = challenge.expiresAt ?? Date().addingTimeInterval(180)
            remainingSeconds = max(0, Int(expiresAt.timeIntervalSinceNow.rounded()))
            phase = .active(url: challenge.url, scanned: false)

            defer { services.account.cancelQRLogin(challenge) }

            let countdownTask = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    let left = max(0, Int(expiresAt.timeIntervalSinceNow.rounded()))
                    remainingSeconds = left
                    if left <= 0 { return }
                }
            }
            defer { countdownTask.cancel() }

            while !Task.isCancelled {
                try await Task.sleep(for: challenge.pollInterval)
                if Date() >= expiresAt {
                    phase = .failed("二维码已过期，请重新登录")
                    return
                }
                let status = try await services.account.pollQRLogin(challenge)
                switch status {
                case .waiting:
                    continue
                case .scanned:
                    phase = .active(url: challenge.url, scanned: true)
                case .expired:
                    phase = .failed("二维码已过期，请重新登录")
                    return
                case .signedIn(let profile):
                    countdownTask.cancel()
                    withAnimation(.snappy) {
                        phase = .succeeded(profile)
                    }
                    try? await Task.sleep(for: .milliseconds(900))
                    onSuccess(profile)
                    dismiss()
                    return
                }
            }
        } catch is CancellationError {
            return
        } catch {
            phase = .failed(AppUIState.errorMessage(for: error, fallback: "请检查网络后重试"))
        }
    }

    private func generateQRCode(from text: String) -> Image? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        #if os(iOS)
        return Image(uiImage: UIImage(cgImage: cgImage))
        #else
        return Image(nsImage: NSImage(cgImage: cgImage, size: NSSize(width: 200, height: 200)))
        #endif
    }
}
