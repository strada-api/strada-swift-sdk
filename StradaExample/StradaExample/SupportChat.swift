import Combine
import StradaChat
import UIKit

/// Owns the app's one StradaChat for as long as the app runs.
@MainActor
final class SupportChat: ObservableObject {
    let strada = StradaChat(settings: .init(
        organizationId: "YOUR_ORG_ID",
        agentId: "YOUR_AGENT_ID",
        // Who the user is, for attribution and analytics; the agent doesn't see it
        metadata: ["name": "Jamie Rivera", "plan": "Premium"]
    ))

    init() {
        strada.getUserToken = { _ in nil } // return a chat session token from your backend here
        // Route your own deep links here; this example lets the system open everything
        strada.onLinkTap = { url in UIApplication.shared.open(url) }
    }
}
