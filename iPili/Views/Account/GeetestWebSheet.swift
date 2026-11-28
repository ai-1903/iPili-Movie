import SwiftUI
import WebKit

/// 原生 Sheet 承载的极验人机验证（参考 PiliPlus GeetestWebviewDialog）。
struct GeetestWebSheet: View {
    @Environment(\.dismiss) private var dismiss
    let challenge: GeetestChallenge
    let onSolved: (GeetestSolution) -> Void

    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var loadAttempt = 0

    var body: some View {
        NavigationStack {
            ZStack {
                GeetestWebViewRepresentable(
                    challenge: challenge,
                    onLoaded: { isLoading = false },
                    onSolved: { solution in
                        onSolved(solution)
                        dismiss()
                    },
                    onError: { message in
                        isLoading = false
                        errorMessage = message
                    },
                    onClosed: {
                        dismiss()
                    }
                )
                .id(loadAttempt)
                .ignoresSafeArea(edges: .bottom)

                if isLoading {
                    ProgressView("正在加载安全验证...")
                        .padding(20)
                        .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
                }

                if let message = errorMessage {
                    failureView(message)
                }
            }
            .navigationTitle("安全验证")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func failureView(_ message: String) -> some View {
        ContentUnavailableView {
            Label("验证加载失败", systemImage: "exclamationmark.shield")
        } description: {
            Text(message)
        } actions: {
            Button("重试", action: retry)
                .buttonStyle(.borderedProminent)
            Button("关闭") { dismiss() }
        }
        .background(Color.platformContentBackground)
    }

    private func retry() {
        errorMessage = nil
        isLoading = true
        loadAttempt += 1
    }
}

#if os(iOS)
private struct GeetestWebViewRepresentable: UIViewRepresentable {
    let challenge: GeetestChallenge
    let onLoaded: () -> Void
    let onSolved: (GeetestSolution) -> Void
    let onError: (String) -> Void
    let onClosed: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(challenge: challenge, onLoaded: onLoaded, onSolved: onSolved, onError: onError, onClosed: onClosed)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "geetest")
        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.bounces = false
        webView.loadHTMLString(Self.buildHTML(gt: challenge.gt, challenge: challenge.challenge), baseURL: URL(string: "https://passport.bilibili.com"))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "geetest")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let challenge: GeetestChallenge
        let onLoaded: () -> Void
        let onSolved: (GeetestSolution) -> Void
        let onError: (String) -> Void
        let onClosed: () -> Void

        init(
            challenge: GeetestChallenge,
            onLoaded: @escaping () -> Void,
            onSolved: @escaping (GeetestSolution) -> Void,
            onError: @escaping (String) -> Void,
            onClosed: @escaping () -> Void
        ) {
            self.challenge = challenge
            self.onLoaded = onLoaded
            self.onSolved = onSolved
            self.onError = onError
            self.onClosed = onClosed
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onError("无法载入安全验证页面，请检查网络后重试")
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            onError("安全验证页面已中断，请重试")
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let event = dict["event"] as? String else { return }
            switch event {
            case "ready":
                onLoaded()
            case "success":
                if let payload = dict["data"] as? [String: Any],
                   let validate = payload["geetest_validate"] as? String, !validate.isEmpty,
                   let seccode = payload["geetest_seccode"] as? String, !seccode.isEmpty,
                   let geeChallenge = payload["geetest_challenge"] as? String, !geeChallenge.isEmpty {
                    onSolved(GeetestSolution(
                        challenge: geeChallenge,
                        validate: validate,
                        seccode: seccode,
                        recaptchaToken: challenge.recaptchaToken
                    ))
                } else {
                    onError("验证结果不完整，请重试")
                }
            case "close":
                onClosed()
            case "error":
                switch dict["data"] as? String {
                case "timeout": onError("安全验证加载超时，请检查网络后重试")
                case "script": onError("无法下载验证组件，请检查网络后重试")
                default: onError("验证码服务暂时不可用，请重试或使用二维码登录")
                }
            default:
                break
            }
        }
    }

    private static func buildHTML(gt: String, challenge: String) -> String {
        let data = try? JSONEncoder().encode(["gt": gt, "challenge": challenge])
        let config = data.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let escapedConfig = config.replacingOccurrences(of: "<", with: "\\u003c")
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
        html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: transparent; display: flex; align-items: center; justify-content: center; font-family: -apple-system, BlinkMacSystemFont, sans-serif; }
        </style>
        </head>
        <body>
        <script>
        const timeout = setTimeout(() => fail("timeout"), 18000);
        function post(event, data) {
            window.webkit.messageHandlers.geetest.postMessage({ event, data: data || null });
        }
        function fail(reason) {
            clearTimeout(timeout);
            post("error", reason);
        }
        function start() {
            try {
                const config = Object.assign(\(escapedConfig), {
                    offline: false, new_captcha: true, product: "bind", https: true
                });
                initGeetest(config, function(captcha) {
                    captcha.onSuccess(() => post("success", captcha.getValidate()));
                    captcha.onError(() => fail("provider"));
                    captcha.onClose(() => post("close"));
                    captcha.onReady(() => {
                        clearTimeout(timeout);
                        post("ready");
                        captcha.verify();
                    });
                });
            } catch (_) {
                fail("provider");
            }
        }
        window.addEventListener("load", () => {
            if (typeof initGeetest === "function") start();
        });
        </script>
        <script src="https://static.geetest.com/static/js/gt.0.5.0.js" defer onerror="fail('script')"></script>
        </body>
        </html>
        """
    }
}
#else
private struct GeetestWebViewRepresentable: NSViewRepresentable {
    let challenge: GeetestChallenge
    let onLoaded: () -> Void
    let onSolved: (GeetestSolution) -> Void
    let onError: (String) -> Void
    let onClosed: () -> Void

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView()
        onError("请使用二维码登录")
        return webView
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#endif
