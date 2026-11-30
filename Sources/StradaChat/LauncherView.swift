import UIKit
import WebKit

/// The floating chat button: widget-app in button mode, 180×90 like the React Native SDK.
/// The web view only draws the button; the whole area takes the tap natively.
@MainActor
final class LauncherView: UIView {
    static let size = CGSize(width: 180, height: 90)

    var onTap: (() -> Void)?
    var onReady: (() -> Void)?
    var onEvent: ((_ eventKey: String, _ data: [String: Any]) -> Void)?

    private let bridge: ChatBridge
    private let webView: WKWebView

    init(settings: StradaChatSettings) {
        let bridge = ChatBridge()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(bridge, name: ChatBridge.handlerName)
        self.bridge = bridge
        self.webView = WKWebView(frame: .zero, configuration: configuration)

        super.init(frame: CGRect(origin: .zero, size: Self.size))

        backgroundColor = .clear
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        // The button sits over the home indicator area; like the React Native SDK, keep the page from being inset for it
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isUserInteractionEnabled = false
        webView.navigationDelegate = self
        webView.frame = bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(webView)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        // VoiceOver can't read the button the web view draws, so the whole view is one labelled button
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Open chat"

        bridge.attach(to: webView)
        bridge.onReady = { [weak self] in self?.onReady?() }
        bridge.onEvent = { [weak self] eventKey, data in self?.onEvent?(eventKey, data) }
        load(settings)
    }

    func load(_ settings: StradaChatSettings) {
        bridge.reset()
        webView.load(URLRequest(url: settings.widgetPageUrl(mode: "button")))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func tapped() {
        onTap?()
    }

    override func accessibilityActivate() -> Bool {
        tapped()
        return true
    }
}

// A button page that can't load mustn't hold back onReady, which waits for the button as well as the chat
extension LauncherView: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame, let response = navigationResponse.response as? HTTPURLResponse, response.statusCode >= 400 {
            onReady?()
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    // Starting another load cancels the one in progress, which isn't a failure
    private func loadFailed(_ error: Error) {
        let error = error as NSError
        guard error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled else { return }
        onReady?()
    }
}
