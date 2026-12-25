import SwiftUI
import WebKit
import UIKit

struct ContentView: View {
    var body: some View {
        WebView()
            .ignoresSafeArea()
            .background(Color(.systemBackground))
    }
}

struct WebView: UIViewRepresentable {
    static let homeURL = URL(string: "https://vm-jp3.tail6b378c.ts.net/")!

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default() // 登录态持久保存

        // 原生震动桥：注入脚本把 navigator.vibrate 接到原生 Taptic Engine，
        // 现有网页的 haptic() 无需改一行就能震。
        let bridge = """
        (function () {
          if (window.__deepmindNative) return;
          window.__deepmindNative = true;
          function send(pattern) {
            try { window.webkit.messageHandlers.deepmindHaptic.postMessage(pattern); } catch (e) {}
          }
          try {
            Object.defineProperty(navigator, 'vibrate', {
              configurable: true,
              value: function (pattern) { send(pattern); return true; }
            });
          } catch (e) { navigator.vibrate = function (p) { send(p); return true; }; }
          window.DeepMindNative = {
            haptic: function (style) { send(style || 'light'); },
            voiceStart: function () {
              try { window.webkit.messageHandlers.deepmindVoice.postMessage('start'); } catch (e) {}
            },
            voiceStop: function () {
              try { window.webkit.messageHandlers.deepmindVoice.postMessage('stop'); } catch (e) {}
            }
          };
        })();
        """
        let script = WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        config.userContentController.add(context.coordinator, name: "deepmindHaptic")
        config.userContentController.add(context.coordinator, name: "deepmindVoice")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.customUserAgent = "DeepMind-iOS/1.0"
        webView.load(URLRequest(url: Self.homeURL))
        context.coordinator.webView = webView

        // 下拉刷新
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.reload), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        context.coordinator.refreshControl = refresh
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        weak var refreshControl: UIRefreshControl?
        private let light = UIImpactFeedbackGenerator(style: .light)
        private let medium = UIImpactFeedbackGenerator(style: .medium)
        private let heavy = UIImpactFeedbackGenerator(style: .heavy)
        private let selection = UISelectionFeedbackGenerator()
        private let notify = UINotificationFeedbackGenerator()

        @objc func reload() { webView?.reload() }

        // MARK: 原生震动
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "deepmindVoice" {
                DispatchQueue.main.async { self.handleVoice(message.body as? String) }
                return
            }
            guard message.name == "deepmindHaptic" else { return }
            DispatchQueue.main.async { self.play(message.body) }
        }

        private func play(_ body: Any) {
            if let style = body as? String {
                switch style {
                case "medium": medium.impactOccurred()
                case "heavy": heavy.impactOccurred()
                case "selection": selection.selectionChanged()
                case "success": notify.notificationOccurred(.success)
                case "warning": notify.notificationOccurred(.warning)
                case "error": notify.notificationOccurred(.error)
                default: light.impactOccurred()
                }
                return
            }
            // navigator.vibrate(pattern)：数字=毫秒，数组=[震,停,震...]
            if let ms = body as? NSNumber {
                impact(forMs: ms.doubleValue)
                return
            }
            if let arr = body as? [Any] {
                var delay = 0.0
                for (i, v) in arr.enumerated() {
                    let ms = (v as? NSNumber)?.doubleValue ?? 0
                    if i % 2 == 0 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay / 1000) { self.impact(forMs: ms) }
                    }
                    delay += ms
                }
            }
        }

        private func impact(forMs ms: Double) {
            if ms >= 60 { heavy.impactOccurred() }
            else if ms >= 25 { medium.impactOccurred() }
            else { light.impactOccurred() }
        }

        // MARK: 原生语音输入（网页发送键左侧语音键按住说话）
        private func handleVoice(_ action: String?) {
            let voice = VoiceInputManager.shared
            voice.onResult = { [weak self] text, isFinal in
                let jsText = (try? JSONSerialization.data(
                    withJSONObject: [text])) .flatMap {
                    String(data: $0, encoding: .utf8) } ?? "[\"\"]"
                self?.webView?.evaluateJavaScript(
                    "window.__deepmindVoiceResult && " +
                    "window.__deepmindVoiceResult(\(jsText)[0], \(isFinal))")
            }
            voice.onError = { [weak self] msg in
                let jsMsg = (try? JSONSerialization.data(
                    withJSONObject: [msg])) .flatMap {
                    String(data: $0, encoding: .utf8) } ?? "[\"\"]"
                self?.webView?.evaluateJavaScript(
                    "window.__deepmindVoiceError && " +
                    "window.__deepmindVoiceError(\(jsMsg)[0])")
            }
            if action == "start" { voice.start() } else { voice.stop() }
        }

        // MARK: 导航
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            refreshControl?.endRefreshing()
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            refreshControl?.endRefreshing()
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            refreshControl?.endRefreshing()
        }

        // 外部链接（非 vm-jp3 域名）交给系统浏览器，站内留在 App 里
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            let host = url.host ?? ""
            let isInternal = host == "vm-jp3.tail6b378c.ts.net" || host.hasSuffix(".tail6b378c.ts.net")
            if navigationAction.navigationType == .linkActivated && !isInternal
                && (url.scheme == "http" || url.scheme == "https") {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        // target=_blank 链接
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                if url.host == "vm-jp3.tail6b378c.ts.net" {
                    webView.load(URLRequest(url: url))
                } else {
                    UIApplication.shared.open(url)
                }
            }
            return nil
        }

        // JS alert/confirm/prompt 原生弹窗
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            presentAlert(title: nil, message: message, actions: [("好", .default, completionHandler)])
        }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            presentAlert(title: nil, message: message, actions: [
                ("取消", .cancel, { completionHandler(false) }),
                ("确定", .default, { completionHandler(true) })
            ])
        }
        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void) {
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            topViewController()?.present(alert, animated: true)
        }

        private func presentAlert(title: String?, message: String,
                                  actions: [(String, UIAlertAction.Style, () -> Void)]) {
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            for (t, s, h) in actions {
                alert.addAction(UIAlertAction(title: t, style: s) { _ in h() })
            }
            topViewController()?.present(alert, animated: true)
        }

        private func topViewController() -> UIViewController? {
            let scene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            var vc = scene?.keyWindow?.rootViewController
            while let presented = vc?.presentedViewController { vc = presented }
            return vc
        }
    }
}
