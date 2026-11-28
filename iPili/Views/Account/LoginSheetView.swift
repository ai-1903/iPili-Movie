import SwiftUI
#if os(iOS)
import UIKit
#endif

/// 未登录时的 Large Detent 登录弹窗（布局严格参考 Apple 账户登录页图 1 & 图 2）。
struct LoginSheetView: View {
    enum LoginMethod: String, CaseIterable, Identifiable {
        case sms = "短信验证码登录"
        case password = "密码登录"
        case qrCode = "二维码登录"
        var id: String { rawValue }
    }

    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var method: LoginMethod = .sms
    @State private var phoneNumber = ""
    @State private var password = ""
    @State private var smsCode = ""
    @State private var captchaKey = ""
    @State private var showSecondField = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    @State private var smsCooldown = 0
    @State private var cooldownTask: Task<Void, Never>?

    @State private var showQRSheet = false
    @State private var showForgotPasswordSafari = false
    @State private var activeGeetest: GeetestChallenge?
    @State private var solvedGeetest: GeetestSolution?
    @State private var pendingCaptchaAction: PendingCaptchaAction?
    @State private var riskChallenge: RiskVerificationChallenge?

    private enum PendingCaptchaAction {
        case sendSMS
        case loginPassword
    }

    @FocusState private var focusedField: Field?
    private enum Field { case phone, second }

    #if os(iOS)
    // iPad presents numberPad as a floating keyboard that can consume the first tap outside it.
    private static var numericKeyboard: UIKeyboardType {
        UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad
    }
    #endif

    private var otherMethods: [LoginMethod] {
        LoginMethod.allCases.filter { $0 != method }
    }

    private var cleanedPhone: String {
        phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canTapContinue: Bool {
        guard !isSubmitting else { return false }
        if !showSecondField {
            return !cleanedPhone.isEmpty
        }
        switch method {
        case .sms:
            return !cleanedPhone.isEmpty && !smsCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .password:
            return !cleanedPhone.isEmpty && !password.isEmpty
        case .qrCode:
            return true
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("BiliBili 账户")
                            .font(.system(size: 32, weight: .bold))
                            .padding(.top, 8)

                    Text("使用二维码、密码或短信验证码登录到 Bilibili")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)

                    // 一体化圆角输入容器（第一步单行，继续后下方无缝连接第二行输入框）
                    VStack(spacing: 0) {
                        TextField("电话号码", text: $phoneNumber)
                            #if os(iOS)
                            .keyboardType(Self.numericKeyboard)
                            .textContentType(.telephoneNumber)
                            #endif
                            .focused($focusedField, equals: .phone)
                            .font(.body)
                            .padding(.horizontal, 18)
                            .frame(height: 54)
                            .submitLabel(.next)
                            .onSubmit {
                                if !showSecondField && !cleanedPhone.isEmpty {
                                    Task { await handleContinue() }
                                }
                            }

                        if showSecondField {
                            Divider()
                                .padding(.horizontal, 16)

                            if method == .sms {
                                HStack(spacing: 10) {
                                    TextField("短信验证码", text: $smsCode)
                                        #if os(iOS)
                                        .keyboardType(Self.numericKeyboard)
                                        .textContentType(.oneTimeCode)
                                        #endif
                                        .focused($focusedField, equals: .second)
                                        .font(.body)
                                        .submitLabel(.go)
                                        .onSubmit {
                                            if canTapContinue { Task { await handleContinue() } }
                                        }

                                    Button {
                                        Task { await requestSMSCode(captcha: nil) }
                                    } label: {
                                        Text(smsCooldown > 0 ? "重新发送 \(smsCooldown) 秒" : "重新发送")
                                            .font(.footnote.monospacedDigit().weight(.medium))
                                            .foregroundStyle(smsCooldown > 0 ? Color.secondary : Color.accentColor)
                                    }
                                    .disabled(smsCooldown > 0 || isSubmitting)
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 18)
                                .frame(height: 54)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            } else if method == .password {
                                SecureField("密码", text: $password)
                                    #if os(iOS)
                                    .textContentType(.password)
                                    #endif
                                    .focused($focusedField, equals: .second)
                                    .font(.body)
                                    .padding(.horizontal, 18)
                                    .frame(height: 54)
                                    .submitLabel(.go)
                                    .onSubmit {
                                        if canTapContinue { Task { await handleContinue() } }
                                    }
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                    }
                    .background(Color.platformSecondaryFill, in: .rect(cornerRadius: 20, style: .continuous))
                    .padding(.top, 26)
                    .animation(.snappy(duration: 0.25), value: showSecondField)
                    .animation(.snappy(duration: 0.2), value: method)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.top, 10)
                            .padding(.horizontal, 4)
                    }

                    // 忘记密码（按 iOS/macOS 自动区分，iOS 使用 Sheet 样式 SFSafariViewController）
                    Button("忘记密码？") {
                        openForgotPassword()
                    }
                    .font(.body)
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 16)

                    // 使用其他登录方式（展示除当前方式外的另外两种）
                    VStack(alignment: .leading, spacing: 10) {
                        Text("使用其他登录方式")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 12) {
                            ForEach(otherMethods) { option in
                                Button {
                                    switchMethod(to: option)
                                } label: {
                                    Label(option.rawValue, systemImage: icon(for: option))
                                        .font(.subheadline.weight(.medium))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(Color.platformTertiaryFill, in: .capsule)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.top, 20)
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)

            // 底部隐私提示与全宽液态玻璃「继续」按钮
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 30))
                    .foregroundStyle(Color.accentColor)

                Text("你的 BiliBili 账户信息仅会在本地加密后传输并用于登录，iPili 不会保存你的账户登录信息。请务必在 iPili 开源仓库或其他受信任渠道下载安装。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    Task { await handleContinue() }
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text("继续")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(canTapContinue ? Color.white : Color.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(.capsule)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(.accentColor)
                .disabled(!canTapContinue)
            }
            .padding(.horizontal, 26)
            .padding(.top, 12)
            .padding(.bottom, 22)
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .close) {
                    dismiss()
                }
            }
        }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .onChange(of: phoneNumber) { _, newValue in
            let digitsOnly = newValue.filter(\.isNumber)
            if method == .sms && digitsOnly != newValue {
                phoneNumber = digitsOnly
            }
        }
        .sheet(isPresented: $showQRSheet) {
            QRLoginSheetView { _ in
                uiState.handleLoginSucceeded()
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showForgotPasswordSafari) {
            SafariSheetView(url: BilibiliConstants.forgotPasswordMobileURL)
                .ignoresSafeArea()
        }
        #endif
        .sheet(item: $activeGeetest, onDismiss: resumeAfterGeetest) { challenge in
            GeetestWebSheet(challenge: challenge) { solution in
                solvedGeetest = solution
            }
        }
        .sheet(item: $riskChallenge) { risk in
            RiskVerificationSheetView(challenge: risk) {
                uiState.handleLoginSucceeded()
            }
        }
        .onDisappear {
            cooldownTask?.cancel()
        }
    }

    private func icon(for method: LoginMethod) -> String {
        switch method {
        case .sms: "message.badge.filled.fill"
        case .password: "key.fill"
        case .qrCode: "qrcode"
        }
    }

    private func switchMethod(to target: LoginMethod) {
        errorMessage = nil
        if target == .qrCode {
            focusedField = nil
            showQRSheet = true
            return
        }
        withAnimation(.snappy(duration: 0.2)) {
            method = target
            if target == .sms {
                password = ""
            } else {
                smsCode = ""
            }
        }
    }

    private func openForgotPassword() {
        focusedField = nil
        #if os(iOS)
        showForgotPasswordSafari = true
        #else
        openURL(BilibiliConstants.forgotPasswordDesktopURL)
        #endif
    }

    private func handleContinue() async {
        guard canTapContinue else { return }
        errorMessage = nil
        focusedField = nil

        if !showSecondField {
            withAnimation(.snappy(duration: 0.25)) {
                showSecondField = true
            }
            if method == .sms {
                await requestSMSCode(captcha: nil)
            } else {
                focusedField = .second
            }
            return
        }

        switch method {
        case .sms:
            await submitSMSLogin()
        case .password:
            await submitPasswordLogin(captcha: nil)
        case .qrCode:
            showQRSheet = true
        }
    }

    private func requestSMSCode(captcha: GeetestSolution?) async {
        guard !isSubmitting, !cleanedPhone.isEmpty else { return }
        focusedField = nil
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let result = try await services.account.sendSMSCode(tel: cleanedPhone, countryCode: 86, captcha: captcha)
            switch result {
            case .sent(let key):
                captchaKey = key
                startCooldown()
                focusedField = .second
            case .captchaRequired(let challenge):
                pendingCaptchaAction = .sendSMS
                activeGeetest = challenge
            }
        } catch {
            errorMessage = AppUIState.errorMessage(for: error, fallback: "发送短信验证码失败，请重试")
        }
    }

    private func submitSMSLogin() async {
        let code = smsCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            errorMessage = "请输入短信验证码"
            return
        }
        guard !captchaKey.isEmpty else {
            await requestSMSCode(captcha: nil)
            return
        }
        isSubmitting = true
        errorMessage = nil
        focusedField = nil
        defer { isSubmitting = false }
        do {
            _ = try await services.account.loginBySMS(tel: cleanedPhone, countryCode: 86, code: code, captchaKey: captchaKey)
            uiState.handleLoginSucceeded()
        } catch {
            errorMessage = AppUIState.errorMessage(for: error, fallback: "验证码登录失败，请检查验证码")
        }
    }

    private func submitPasswordLogin(captcha: GeetestSolution?) async {
        guard !password.isEmpty else {
            errorMessage = "请输入密码"
            return
        }
        isSubmitting = true
        errorMessage = nil
        focusedField = nil
        defer { isSubmitting = false }
        do {
            let result = try await services.account.loginByPassword(username: cleanedPhone, password: password, captcha: captcha)
            switch result {
            case .signedIn:
                uiState.handleLoginSucceeded()
            case .captchaRequired(let challenge):
                pendingCaptchaAction = .loginPassword
                activeGeetest = challenge
            case .riskVerificationRequired(let risk):
                riskChallenge = risk
            }
        } catch {
            errorMessage = AppUIState.errorMessage(for: error, fallback: "密码登录失败，请检查账号或密码")
        }
    }

    private func resumeAfterGeetest() {
        defer {
            solvedGeetest = nil
            pendingCaptchaAction = nil
        }
        guard let solution = solvedGeetest, let action = pendingCaptchaAction else { return }
        Task {
            switch action {
            case .sendSMS:
                await requestSMSCode(captcha: solution)
            case .loginPassword:
                await submitPasswordLogin(captcha: solution)
            }
        }
    }

    private func startCooldown() {
        cooldownTask?.cancel()
        smsCooldown = 60
        cooldownTask = Task {
            while smsCooldown > 0, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                smsCooldown = max(0, smsCooldown - 1)
            }
        }
    }
}

/// 密码登录触发账号风控时的原生手机号二次验证弹窗。
private struct RiskVerificationSheetView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    let challenge: RiskVerificationChallenge
    let onVerified: () -> Void

    @State private var code = ""
    @State private var captchaKey = ""
    @State private var cooldown = 0
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var geetest: GeetestChallenge?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(challenge.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !challenge.maskedPhone.isEmpty {
                        LabeledContent("验证手机号", value: challenge.maskedPhone)
                    }
                }

                Section {
                    HStack {
                        TextField("短信验证码", text: $code)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            #endif
                        Button(cooldown > 0 ? "重新发送 \(cooldown) 秒" : "发送验证码") {
                            Task { await prepareSendCode() }
                        }
                        .disabled(cooldown > 0 || isLoading)
                    }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await verify() }
                    } label: {
                        HStack {
                            Spacer()
                            if isLoading { ProgressView() } else { Text("确认验证") }
                            Spacer()
                        }
                    }
                    .disabled(code.isEmpty || captchaKey.isEmpty || isLoading)
                }
            }
            .navigationTitle("安全验证")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .sheet(item: $geetest) { item in
                GeetestWebSheet(challenge: item) { solution in
                    Task { await sendRiskSMS(with: solution) }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func prepareSendCode() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            geetest = try await services.account.preCapture()
        } catch {
            errorMessage = AppUIState.errorMessage(for: error, fallback: "获取安全验证失败")
        }
    }

    private func sendRiskSMS(with solution: GeetestSolution) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            captchaKey = try await services.account.sendRiskSMSCode(challenge: challenge, captcha: solution)
            cooldown = 60
            Task {
                while cooldown > 0 {
                    try? await Task.sleep(for: .seconds(1))
                    cooldown = max(0, cooldown - 1)
                }
            }
        } catch {
            errorMessage = AppUIState.errorMessage(for: error, fallback: "发送验证码失败")
        }
    }

    private func verify() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await services.account.verifyRiskSMS(challenge: challenge, code: code, captchaKey: captchaKey)
            dismiss()
            onVerified()
        } catch {
            errorMessage = AppUIState.errorMessage(for: error, fallback: "验证失败，请重试")
        }
    }
}
