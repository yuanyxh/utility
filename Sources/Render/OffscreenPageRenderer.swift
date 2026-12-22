import AppKit
import WebKit

/// One rendered page. `html` is the live DOM, truncated to the caller's limit.
struct RenderedPage {
    let ok: Bool
    let status: String
    let requestedURL: String
    let finalURL: String
    let html: String
    let truncated: Bool
    let textChars: Int
    let elapsedMS: Int
    let error: String?

    var json: String {
        var payload: [String: ConfigValue] = [
            "ok": .bool(ok),
            "status": .string(status),
            "requested_url": .string(requestedURL),
            "final_url": .string(finalURL),
            "html": .string(html),
            "truncated": .bool(truncated),
            "text_chars": .int(textChars),
            "elapsed_ms": .int(elapsedMS),
        ]
        if let error { payload["error"] = .string(error) }
        let data =
            (try? ConfigValue.object(payload).jsonData(pretty: false, sortedKeys: true))
            ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

/// Offscreen WKWebView renderer, modelled on `GoogleSearchProbe`.
/// A hidden window keeps WebKit from throttling rendering in a CLI process.
final class OffscreenPageRenderer: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let requestedURL: URL
    private let timeout: TimeInterval
    private let maxChars: Int
    private let completion: (RenderedPage) -> Void
    private let webView: WKWebView
    private let window: NSWindow
    private let startedAt = Date()
    private var finished = false
    private var lastTextLength = -1
    private var stableSamples = 0

    init(
        url: URL,
        timeout: TimeInterval,
        maxChars: Int,
        completion: @escaping (RenderedPage) -> Void,
    ) {
        requestedURL = url
        self.timeout = max(1, timeout)
        self.maxChars = max(1000, maxChars)
        self.completion = completion

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 1024, height: 768),
            configuration: configuration,
        )
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1024, height: 768),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
        )
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.isMovable = false
        window = panel

        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        panel.contentView?.addSubview(webView)
    }

    func start() {
        webView.load(URLRequest(url: requestedURL))
        schedulePoll(0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.finishOnTimeout()
        }
    }

    // MARK: - Polling

    private func schedulePoll(_ delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.poll()
        }
    }

    private func poll() {
        guard !finished else { return }
        webView.evaluateJavaScript(Self.probeJS) { [weak self] value, _ in
            guard let self, !finished else { return }
            guard
                let text = value as? String,
                let data = text.data(using: .utf8),
                let object = try? ConfigValue.loadJSON(data)
            else {
                schedulePoll(0.5)
                return
            }
            let ready = object["ready"]?.stringValue ?? ""
            let length = object["text"]?.flexibleIntValue ?? 0
            let stable = length > 0 && length == lastTextLength
            lastTextLength = length
            stableSamples = stable ? stableSamples + 1 : 0
            if ready == "complete", stableSamples >= 1 {
                capture()
            } else {
                schedulePoll(0.5)
            }
        }
    }

    private func capture() {
        webView.evaluateJavaScript(Self.htmlJS) { [weak self] value, error in
            guard let self, !finished else { return }
            if let error {
                finish(status: "render_failed", html: "", textChars: lastTextLength, error: error.localizedDescription)
                return
            }
            let full = (value as? String) ?? ""
            let truncated = full.count > maxChars
            let html = truncated ? String(full.prefix(maxChars)) : full
            let status = lastTextLength > 0 ? "ok" : "empty"
            finish(
                status: status,
                html: html,
                truncated: truncated,
                textChars: lastTextLength,
                error: truncated ? "html truncated to \(maxChars) chars" : nil,
            )
        }
    }

    private func finishOnTimeout() {
        guard !finished else { return }
        finish(
            status: "render_timeout",
            html: "",
            truncated: false,
            textChars: max(0, lastTextLength),
            error: "render timed out",
        )
    }

    private func finish(
        status: String,
        html: String,
        truncated: Bool = false,
        textChars: Int,
        error: String?,
    ) {
        guard !finished else { return }
        finished = true
        let finalURL = webView.url?.absoluteString ?? requestedURL.absoluteString
        window.orderOut(nil)
        webView.stopLoading()
        webView.removeFromSuperview()
        let page = RenderedPage(
            ok: status == "ok",
            status: status,
            requestedURL: requestedURL.absoluteString,
            finalURL: finalURL,
            html: html,
            truncated: truncated,
            textChars: textChars,
            elapsedMS: Int(Date().timeIntervalSince(startedAt) * 1000),
            error: error,
        )
        completion(page)
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void,
    ) {
        guard let url = navigationAction.request.url,
            let scheme = url.scheme?.lowercased()
        else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(["http", "https"].contains(scheme) ? .allow : .cancel)
    }

    func webView(
        _: WKWebView,
        didFail _: WKNavigation!,
        withError error: Error,
    ) {
        navigationFailed(error)
    }

    func webView(
        _: WKWebView,
        didFailProvisionalNavigation _: WKNavigation!,
        withError error: Error,
    ) {
        navigationFailed(error)
    }

    private func navigationFailed(_ error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        finish(status: "network_error", html: "", textChars: 0, error: nsError.localizedDescription)
    }

    func webView(
        _: WKWebView,
        createWebViewWith _: WKWebViewConfiguration,
        for _: WKNavigationAction,
        windowFeatures _: WKWindowFeatures,
    ) -> WKWebView? {
        nil
    }

    // MARK: - Scripts

    private static let probeJS = """
        (function () {
          var body = document.body;
          return JSON.stringify({
            ready: document.readyState,
            text: body ? body.innerText.length : 0
          });
        })();
        """

    private static let htmlJS = """
        (function () {
          return document.documentElement ? document.documentElement.outerHTML : "";
        })();
        """
}
