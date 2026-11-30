import UIKit

/// The Strada chat for UIKit and SwiftUI apps. Mirrors the React Native SDK's `StradaWidget` and its ref methods.
/// The chat is presented full screen over the app's topmost screen.
@MainActor
public final class StradaChat {
    public typealias EventHandler = (_ data: [String: Any], _ context: StradaEventContext) -> Void

    public private(set) var settings: StradaChatSettings

    /// Called each time the chat is ready, once the floating button has loaded (or failed to) too when it's shown.
    public var onReady: (() -> Void)?
    public var onMinimize: (() -> Void)?
    /// Returns a chat session token from your backend, which gets it from
    /// `POST /api/chat-deployments/{deploymentId}/sessions`. The chat ID is nil for a new chat, and set to resume
    /// a chat or replace an expired token. The widget waits up to 5 seconds.
    public var getUserToken: ((_ chatId: String?) async throws -> String?)?
    /// Receives links tapped in the chat, so the app can route its own deep links. The chat stays open;
    /// call `close()` when the link leads elsewhere in the app. Without it, the system opens the link.
    /// Set it before opening the chat.
    public var onLinkTap: ((URL) -> Void)?

    // UIKit ignores a present during a dismissal animation and a dismiss during a presentation animation,
    // so open() and close() set where the chat should end up and it gets there once the animation finishes
    private enum State {
        case closed
        case opening
        case open
        case closing
    }

    private var state = State.closed
    private var wantsOpen = false
    // The chat on screen or opening; nil once it starts closing
    private var chat: ChatViewController?
    // Also read by deinit, which can't wait for the main actor; only ever written on the main actor
    nonisolated(unsafe) private var launcher: LauncherView?
    private var isLauncherReady = false
    // Like the React Native SDK: onReady fires once per chat, and again after an agent switch
    private var isReadyFired = false
    // Set by open(agentId:) and kept for later opens, like the React Native SDK
    private var agentIdOverride: String?
    private var subscriptions: [Int: (eventKey: String, handler: EventHandler)] = [:]
    private var nextSubscriptionId = 1

    public init(settings: StradaChatSettings) {
        self.settings = settings.withJSONValues
    }

    // Like the React Native SDK unmounting: an app that releases its StradaChat mustn't leave a dead button on the window
    deinit {
        let launcher = launcher
        Task { @MainActor in launcher?.removeFromSuperview() }
    }

    public var isOpen: Bool { wantsOpen }

    /// Adds the floating chat button to the bottom-right of the app's window. Call it once the app's
    /// UI is on screen, and again after replacing the window's root view controller, which covers it.
    public func showButton() {
        if let launcher {
            launcher.superview?.bringSubviewToFront(launcher)
            return
        }
        guard let window else { return }
        let launcher = LauncherView(settings: currentSettings)
        launcher.onTap = { [weak self] in self?.open() }
        // The button reloads after an agent switch; onReady has already had its answer
        launcher.onReady = { [weak self] in
            guard let self, !isLauncherReady else { return }
            isLauncherReady = true
            triggerReadyIfLoaded()
        }
        launcher.onEvent = { [weak self] eventKey, data in self?.handleEvent(eventKey, data) }
        launcher.isHidden = isOpen
        launcher.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(launcher)
        NSLayoutConstraint.activate([
            // The button page draws itself against its right edge, in right-to-left apps too
            launcher.rightAnchor.constraint(equalTo: window.rightAnchor),
            launcher.bottomAnchor.constraint(equalTo: window.bottomAnchor),
            launcher.widthAnchor.constraint(equalToConstant: LauncherView.size.width),
            launcher.heightAnchor.constraint(equalToConstant: LauncherView.size.height)
        ])
        self.launcher = launcher
    }

    /// Removes the floating chat button, like the React Native SDK's `hideButton` prop turning on.
    /// `showButton()` adds it back.
    public func hideButton() {
        // A ready chat may be waiting only on this button
        let wasHoldingBackReady = launcher != nil && !isLauncherReady
        launcher?.removeFromSuperview()
        launcher = nil
        isLauncherReady = false
        if wasHoldingBackReady { triggerReadyIfLoaded() }
    }

    /// Opens the chat. A different `agentId` reloads it with that agent, in place when it's already open.
    /// With a `deploymentId`, the deployment picks the agent and `agentId` is ignored.
    public func open(agentId: String? = nil) {
        if let agentId, settings.deploymentId == nil, agentId != currentAgentId {
            agentIdOverride = agentId
            isReadyFired = false
            // The button is themed per agent. Like the React Native SDK, ready doesn't wait for it to reload.
            launcher?.load(currentSettings)
        }
        if let chat, chat.agentId != currentAgentId {
            chat.load(currentSettings)
        }
        wantsOpen = true
        update()
    }

    public func close() {
        wantsOpen = false
        update()
    }

    /// Closes the chat and clears the one the widget would resume, e.g. when the user logs out.
    /// The next chat this device opens starts fresh, even after the app restarts.
    public func resetChat() {
        close()
        UserDefaults.standard.set(true, forKey: Self.clearStoredChatKey)
    }

    public func toggle() {
        isOpen ? close() : open()
    }

    /// Merges into the metadata and sends it to the open chat.
    public func setMetadata(_ data: [String: Any]) {
        let data = StradaChatSettings.jsonCompatible(data)
        settings.metadata.merge(data) { $1 }
        chat?.setMetadata(data)
    }

    /// Merges into the agent variables; the widget receives them the next time the chat opens.
    public func setAgentVariables(_ data: [String: Any]) {
        settings.agentVariables.merge(StradaChatSettings.jsonCompatible(data)) { $1 }
    }

    /// Merges into the secure metadata; the widget receives it the next time the chat opens.
    public func setSecureMetadata(_ data: [String: Any]) {
        settings.secureMetadata.merge(StradaChatSettings.jsonCompatible(data)) { $1 }
    }

    public func setDarkMode(_ enabled: Bool) {
        settings.darkMode = enabled
        chat?.setDarkMode(enabled)
    }

    /// Calls `handler` each time the widget sends the event `eventKey` (see `StradaEvent`), or any event
    /// under it: `strada:chat` also receives `strada:chat:minimize`. Returns an ID for `unsubscribeEvent(_:)`.
    @discardableResult
    public func subscribeEvent(_ eventKey: String, handler: @escaping EventHandler) -> Int {
        let subscriptionId = nextSubscriptionId
        nextSubscriptionId += 1
        subscriptions[subscriptionId] = (eventKey, handler)
        return subscriptionId
    }

    public func unsubscribeEvent(_ subscriptionId: Int) {
        subscriptions[subscriptionId] = nil
    }

    private var currentAgentId: String? { agentIdOverride ?? settings.agentId }

    private var currentSettings: StradaChatSettings {
        var current = settings
        current.agentId = currentAgentId
        return current
    }

    private func trigger(_ eventKey: String, _ data: [String: Any]) {
        let context = StradaEventContext(eventKey: eventKey)
        // In subscription order, like the React Native SDK's EventBus
        subscriptions.sorted { $0.key < $1.key }
            .map(\.value)
            .filter { eventKey == $0.eventKey || eventKey.hasPrefix($0.eventKey + ":") }
            .forEach { $0.handler(data, context) }
    }

    // Like the React Native SDK: once the chat is ready, and the button too when it's shown
    private func triggerReadyIfLoaded() {
        guard !isReadyFired, chat?.isReady == true, launcher == nil || isLauncherReady else { return }
        isReadyFired = true
        trigger(StradaEvent.ready, ["isLoaded": true])
        onReady?()
    }

    private func handleEvent(_ eventKey: String, _ data: [String: Any]) {
        if eventKey == StradaEvent.chatMinimize {
            close()
            onMinimize?()
        }
        trigger(eventKey, data)
    }

    // Mid-animation, the animation's completion calls this again
    private func update() {
        if wantsOpen, state == .closed { present() }
        if !wantsOpen, state == .open { dismiss() }
    }

    private func present() {
        // UIKit refuses to present from a screen that's mid-transition or not yet in the window, e.g. a new root's
        // viewDidLoad, and then never calls the completion, which would leave the chat opening for good.
        // Staying closed lets the next open() work.
        guard let presenter = topViewController, presenter.viewIfLoaded?.window != nil,
              presenter.presentedViewController == nil, !presenter.isBeingPresented else {
            wantsOpen = false
            return
        }
        let chat = ChatViewController(settings: currentSettings)
        chat.modalPresentationStyle = .fullScreen
        chat.modalTransitionStyle = settings.animation == .fade ? .crossDissolve : .coverVertical
        chat.onLinkTap = onLinkTap
        // These hold self strongly so minimize still works if the app drops its StradaChat while the chat
        // is on screen; the cycle ends when the dismissed chat is released. A chat that's already closing is ignored.
        chat.getUserToken = { chatId in try await self.getUserToken?(chatId) }
        chat.onReady = { [unowned chat] in
            guard self.chat === chat else { return }
            self.triggerReadyIfLoaded()
        }
        chat.onEvent = { [unowned chat] eventKey, data in
            guard self.chat === chat else { return }
            self.handleEvent(eventKey, data)
        }
        // The app took the chat down itself, e.g. by dismissing a screen below it
        chat.onDismiss = { [unowned chat] in
            guard self.chat === chat else { return }
            self.chat = nil
            self.state = .closed
            self.wantsOpen = false
            self.launcher?.isHidden = false
        }
        self.chat = chat
        isReadyFired = false
        state = .opening
        launcher?.isHidden = true
        presenter.present(chat, animated: settings.animation != .none) { [weak self] in
            guard let self, state == .opening else { return }
            state = .open
            update()
        }
    }

    private func dismiss() {
        guard let chat else { return }
        self.chat = nil
        launcher?.isHidden = false
        guard let presenter = chat.presentingViewController else {
            state = .closed
            return
        }
        state = .closing
        // Asking the presenter dismisses the chat along with anything it presented, like the photo picker
        presenter.dismiss(animated: settings.animation != .none) { [weak self] in
            guard let self else { return }
            state = .closed
            update()
        }
    }

    // The key window, or the active scene's window when none is key yet
    private var window: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.first { $0.activationState == .foregroundActive }?.windows.first
    }

    private var topViewController: UIViewController? {
        var top = window?.rootViewController
        // A screen still animating its dismissal can't present anything
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }

    static let clearStoredChatKey = "com.getstrada.chat.clearStoredChat"
}
