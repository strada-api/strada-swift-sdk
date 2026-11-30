import WebKit

/// Passes `{ type, payload }` messages between the app and widget-app (`apps/widget-app/src/sdk-bridge.ts`).
/// Messages sent before the widget reports `STRADA_READY` are queued and flushed after `onReady` runs.
@MainActor
final class ChatBridge: NSObject, WKScriptMessageHandler {
    static let handlerName = "strada"

    var onReady: (() -> Void)?
    var onEvent: ((_ eventKey: String, _ data: [String: Any]) -> Void)?
    var onMessage: ((_ type: String, _ payload: Any?) -> Void)?

    private weak var webView: WKWebView?
    private var isReady = false
    private var queuedMessages: [String] = []

    func attach(to webView: WKWebView) {
        self.webView = webView
    }

    func send(_ type: String, payload: [String: Any]? = nil) {
        var message: [String: Any] = ["type": type]
        if let payload {
            message["payload"] = payload
        }
        // A non-JSON value (e.g. a Date in metadata) would raise an Objective-C exception that try? can't catch
        guard JSONSerialization.isValidJSONObject(message),
              let data = try? JSONSerialization.data(withJSONObject: message),
              let json = String(data: data, encoding: .utf8) else { return }

        if isReady {
            post(json)
        } else {
            queuedMessages.append(json)
        }
    }

    /// Waits for the next `STRADA_READY`, from a page that's loading again. Queued messages wait for it too.
    func reset() {
        isReady = false
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? String,
              let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else { return }

        if type == "STRADA_READY" {
            guard !isReady else { return }
            isReady = true
            onReady?()
            queuedMessages.forEach(post)
            queuedMessages.removeAll()
            return
        }

        if type == "STRADA_EVENT" {
            guard let payload = json["payload"] as? [String: Any], let eventKey = payload["eventKey"] as? String else { return }
            onEvent?(eventKey, payload["data"] as? [String: Any] ?? [:])
            return
        }

        onMessage?(type, json["payload"])
    }

    // widget-app listens for window "message" events and accepts object data
    private func post(_ json: String) {
        webView?.evaluateJavaScript("window.postMessage(\(json), '*');")
    }
}
