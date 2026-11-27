import SwiftUI
import WebKit

/// 原生 Sheet 承载的极验人机验证（参考 PiliPlus GeetestWebviewDialog）。
struct GeetestWebSheet: View {
    @Environment(\.dismiss) private var dismiss
    let challenge: GeetestChallenge
    let onSolved: (GeetestSolution) -> Void

    @State private var isLoading = true
    @State private var errorMessage: String?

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
                .ignoresSafeArea(edges: .bottom)

                if isLoading {
                    ProgressView("正在加载安全验证...")
                        .padding(20)
                        .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
                }

                if let errorMessage {
                    ContentUnavailableView {
                        Label("验证加载失败", systemImage: "exclamationmark.shield")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("关闭") { dismiss() }
                            .buttonStyle(.borderedProminent)
                    }
                    .background(Color(.systemBackground))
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
        webView.customUserAgent = BilibiliConstants.mobileUserAgent
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.bounces = false
        webView.loadHTMLString(Self.buildHTML(gt: challenge.gt, challenge: challenge.challenge), baseURL: URL(string: "https://passport.bilibili.com"))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "geetest")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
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
                onError("验证码服务暂时不可用，请稍后重试或使用二维码登录")
            default:
                break
            }
        }
    }

    private static func buildHTML(gt: String, challenge: String) -> String {
        let ts = Int(Date().timeIntervalSince1970 * 1000)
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
        var C, S, T, t;
        function post(evt, data) {
            window.webkit.messageHandlers.geetest.postMessage({ event: evt, data: data || null });
        }
        T = function() {
            if (C && S && !t) {
                t = Geetest(C)
                    .onReady(function() { post("ready"); t.verify(); })
                    .onSuccess(function() { post("success", t.getValidate()); })
                    .onError(function(o) { post("error", o); })
                    .onClose(function() { post("close"); });
            }
        };
        window.geetest_\(ts) = function(d) {
            if (!d || d.status !== "success") { post("error", d); return; }
            C = Object.assign({
                gt: "\(gt)",
                challenge: "\(challenge)",
                offline: false,
                new_captcha: true,
                product: "bind",
                width: "100%",
                https: true,
                protocol: "https://"
            }, d.data);
            T();
        };
        function G() { S = 1; T(); }
        function E() { post("error", "load_failed"); }
        </script>
        <script src="https://static.geetest.com/static/js/fullpage.0.0.0.js" onload="G()" onerror="E()"></script>
        <script src="https://api.geetest.com/gettype.php?gt=\(gt)&callback=geetest_\(ts)" onerror="E()"></script>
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
