import UIKit
import WebKit

/// Full-screen chat: loads widget-app in chat mode and runs the READY → INIT handshake.
@MainActor
final class ChatViewController: UIViewController, UIScrollViewDelegate {
    var onReady: (() -> Void)?
    var onEvent: ((_ eventKey: String, _ data: [String: Any]) -> Void)?
    /// Called when the chat leaves the screen for good, including when the app takes it down itself.
    var onDismiss: (() -> Void)?
    var getUserToken: ((String?) async throws -> String?)?
    var onLinkTap: ((URL) -> Void)?

    private(set) var isReady = false
    private var settings: StradaChatSettings
    private let bridge: ChatBridge
    private let webView: WKWebView
    // Covers the blank page until widget-app reports READY and renders its own loading state
    private let loadingIndicator = UIActivityIndicatorView(style: .medium)
    private let errorView = ChatErrorView()
    private var readyTimeout: Task<Void, Never>?
    private var keyboardHeight: CGFloat = 0

    init(settings: StradaChatSettings) {
        self.settings = settings

        let bridge = ChatBridge()
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.add(bridge, name: ChatBridge.handlerName)
        self.bridge = bridge
        self.webView = WKWebView(frame: .zero, configuration: configuration)

        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Match the widget's appearance so the status bar stays readable
        overrideUserInterfaceStyle = settings.darkMode ? .dark : .light
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.isScrollEnabled = false
        // widget-app pads itself for the notch and home indicator from the INIT insets, so WebKit mustn't inset the page as well
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.delegate = self
        webView.uiDelegate = self
        webView.navigationDelegate = self
        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        #endif

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.color = .gray
        view.addSubview(loadingIndicator)
        errorView.isHidden = true
        errorView.translatesAutoresizingMaskIntoConstraints = false
        errorView.onRetry = { [weak self] in self?.load() }
        // Leaves the way minimize does, so the app hears about it the same way
        errorView.onClose = { [weak self] in self?.onEvent?(StradaEvent.chatMinimize, [:]) }
        view.addSubview(errorView)
        NSLayoutConstraint.activate([
            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorView.topAnchor.constraint(equalTo: view.topAnchor),
            errorView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            errorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        bridge.attach(to: webView)
        // Sent at READY rather than queued earlier, so the safe-area insets are read once the view is on screen
        bridge.onReady = { [weak self] in
            guard let self else { return }
            isReady = true
            readyTimeout?.cancel()
            loadingIndicator.stopAnimating()
            // A slow page can still report READY after the timeout showed the error
            errorView.isHidden = true
            bridge.send("STRADA_INIT", payload: initPayload)
            UserDefaults.standard.removeObject(forKey: StradaChat.clearStoredChatKey)
            bridge.send("STRADA_WIDGET_OPENED", payload: openedPayload)
            onReady?()
        }
        bridge.onEvent = { [weak self] eventKey, data in self?.onEvent?(eventKey, data) }
        bridge.onMessage = { [weak self] type, payload in
            if type == "STRADA_REQUEST_USER_TOKEN" {
                self?.sendUserToken(chatId: (payload as? [String: Any])?["chatId"] as? String)
            }
        }
        observeKeyboard()

        load()
    }

    // Like the React Native SDK's Modal: portrait on iPhone, any orientation on iPad
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        let chatOrientations: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
        let appOrientations = UIApplication.shared.supportedInterfaceOrientations(for: viewIfLoaded?.window)
        // UIKit throws when a screen supports none of the app's orientations
        return chatOrientations.intersection(appOrientations).isEmpty ? appOrientations : chatOrientations
    }

    // Also runs when the app takes the chat down itself: UIKit dismisses it along with a screen below it, and
    // when the app replaces its root view controller. Covering the chat with a screen of its own, like the camera, isn't leaving.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        readyTimeout?.cancel()
        onDismiss?()
    }

    /// Loads the chat again with `settings`, like the React Native SDK reloads its web view for another agent.
    func load(_ settings: StradaChatSettings) {
        self.settings = settings
        load()
    }

    private func load() {
        errorView.isHidden = true
        loadingIndicator.startAnimating()
        webView.load(URLRequest(url: settings.widgetPageUrl(mode: "chat")))
        // A widget that loads but never reports READY would leave the spinner up for good
        readyTimeout?.cancel()
        readyTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled else { return }
            self?.showError()
        }
    }

    private func showError() {
        readyTimeout?.cancel()
        loadingIndicator.stopAnimating()
        errorView.isHidden = false
    }

    // widget-app sizes itself from these, the same messages the React Native SDK sends
    private func observeKeyboard() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardDidShow), name: UIResponder.keyboardDidShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardWillHide), name: UIResponder.keyboardWillHideNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardDidHide), name: UIResponder.keyboardDidHideNotification, object: nil)
    }

    @objc private func keyboardWillShow(_ notification: Notification) {
        sendKeyboardHeight(keyboardHeight(of: notification), phase: "willShow")
    }

    @objc private func keyboardDidShow(_ notification: Notification) {
        sendKeyboardHeight(keyboardHeight(of: notification), phase: "didShow")
    }

    @objc private func keyboardWillHide() {
        sendKeyboardHeight(0, phase: "willHide")
    }

    @objc private func keyboardDidHide() {
        sendKeyboardHeight(0, phase: "didHide")
    }

    private func keyboardHeight(of notification: Notification) -> CGFloat {
        let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        return (frame?.height ?? 0).rounded(.up)
    }

    private func sendKeyboardHeight(_ height: CGFloat, phase: String) {
        keyboardHeight = height
        bridge.send("STRADA_KEYBOARD_HEIGHT", payload: ["height": height, "phase": phase])
    }

    var agentId: String? { settings.agentId }

    // Kept in settings too, so a reload starts from the latest values
    func setMetadata(_ data: [String: Any]) {
        settings.metadata.merge(data) { $1 }
        bridge.send("STRADA_SET_METADATA", payload: data)
    }

    func setDarkMode(_ enabled: Bool) {
        settings.darkMode = enabled
        overrideUserInterfaceStyle = enabled ? .dark : .light
        bridge.send("STRADA_SET_DARK_MODE", payload: ["darkMode": enabled])
    }

    private var safeAreaInsets: [String: CGFloat] {
        let insets = view.window?.safeAreaInsets ?? view.safeAreaInsets
        return [
            "top": insets.top.rounded(.up),
            "bottom": insets.bottom.rounded(.up),
            "left": insets.left.rounded(.up),
            "right": insets.right.rounded(.up)
        ]
    }

    private var openedPayload: [String: Any] {
        var payload: [String: Any] = [
            "agentVariables": settings.agentVariables,
            "metadata": settings.metadata,
            "secureMetadata": settings.secureMetadata,
            "safeAreaInsets": safeAreaInsets
        ]
        payload["agentId"] = settings.agentId
        return payload
    }

    private var initPayload: [String: Any] {
        var payload = openedPayload
        payload["organizationId"] = settings.organizationId
        payload["deploymentId"] = settings.deploymentId
        payload["keyboardHeight"] = keyboardHeight
        payload["darkMode"] = settings.darkMode
        payload["clearStoredChat"] = UserDefaults.standard.bool(forKey: StradaChat.clearStoredChatKey)
        return payload
    }

    // WebKit scrolls the page to reveal a focused input even with scrolling disabled, which pushes
    // the widget's header off screen. widget-app lays itself out for the keyboard, so keep the page pinned.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.contentOffset != .zero else { return }
        scrollView.contentOffset = .zero
    }

    // A missing or failing provider answers null, which token deployments refuse
    private func sendUserToken(chatId: String?) {
        Task { [weak self] in
            let token = try? await self?.getUserToken?(chatId)
            self?.bridge.send("STRADA_USER_TOKEN_RESPONSE", payload: ["token": token ?? NSNull()])
        }
    }
}

// A plain WKWebView ignores the chat's links: they open with target="_blank" or window.open
extension ChatViewController: WKUIDelegate, WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            openLink(url)
        }
        return nil
    }

    // A same-window link to another site would replace the chat, so it opens outside the widget too
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.navigationType == .linkActivated,
              let url = navigationAction.request.url,
              url.host != settings.widgetUrl.host else { return .allow }
        openLink(url)
        return .cancel
    }

    // Without onLinkTap the system opens it, so a link never does nothing
    private func openLink(_ url: URL) {
        guard let onLinkTap else { return UIApplication.shared.open(url) }
        onLinkTap(url)
    }

    // A new page sends READY again and needs INIT again
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isReady = false
        bridge.reset()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame, let response = navigationResponse.response as? HTTPURLResponse, response.statusCode >= 400 {
            showError()
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showError()
    }

    // Starting another load cancels the one in progress, which isn't a failure
    private func navigationFailed(_ error: Error) {
        let error = error as NSError
        guard error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled else { return }
        showError()
    }
}
