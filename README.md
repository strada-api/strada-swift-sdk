# Strada iOS SDK

The official Swift SDK for embedding the Strada chat widget in an iOS app. It mirrors the React Native SDK's `StradaWidget`.

## Requirements

- iOS 15+
- Xcode 16+ (Swift 6 tools)

## Installation

### Xcode

File → Add Package Dependencies, enter `https://github.com/strada-api/strada-swift-sdk`, and add the `StradaChat` library to your app target.

### Package.swift

```swift
dependencies: [
    .package(url: "https://github.com/strada-api/strada-swift-sdk", from: "0.1.0")
],
targets: [
    .target(name: "YourApp", dependencies: [.product(name: "StradaChat", package: "strada-swift-sdk")])
]
```

## Basic Usage

Create one `StradaChat` and keep it for as long as your app runs. Releasing it removes the floating button. Copy the deployment ID from Deploy › Chat.

### SwiftUI

```swift
import Combine
import StradaChat
import SwiftUI

@MainActor
final class SupportChat: ObservableObject {
    let strada = StradaChat(settings: .init(deploymentId: "your_deployment_id"))
}

struct ContentView: View {
    @StateObject private var chat = SupportChat()

    var body: some View {
        Button("Open Chat") { chat.strada.open() }
            .onAppear { chat.strada.showButton() }
    }
}
```

`onAppear` runs again each time a full-screen screen over it closes, the chat included. If your app calls `hideButton()`, skip `showButton()` there while the button should stay hidden.

### UIKit

```swift
import StradaChat
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    // Owned here, not by a screen, so the floating button keeps working when screens come and go
    let strada = StradaChat(settings: .init(deploymentId: "your_deployment_id"))

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = HomeViewController()
        window.makeKeyAndVisible()
        self.window = window
        // Once, not in sceneDidBecomeActive, which also runs on returning to the app and would undo a hideButton()
        strada.showButton()
    }
}
```

If you later replace `window.rootViewController`, for example after sign-in, call `showButton()` again to bring the button back on top.

Open the chat from your own button with `strada.open()`.

The chat opens full screen over your app's topmost screen. On iPhone it stays in portrait; on iPad it follows the device.

## Settings

Pass these to `StradaChatSettings(...)`, with a `deploymentId`, or an `organizationId` and `agentId` for embed code from before deployments.

| Setting          | Type                       | Default                        | Description                                                    |
| ---------------- | -------------------------- | ------------------------------ | -------------------------------------------------------------- |
| `deploymentId`   | `String`                   |                                | Your chat deployment ID                                        |
| `organizationId` | `String`                   |                                | Your Strada organization ID                                    |
| `agentId`        | `String`                   |                                | Your Strada agent ID                                           |
| `widgetUrl`      | `URL`                      | `https://widget.getstrada.com` | Widget URL                                                     |
| `agentVariables` | `[String: Any]`            | `[:]`                          | Custom variables to pass to the agent                          |
| `metadata`       | `[String: Any]`            | `[:]`                          | For attribution and analytics; the agent doesn't see it        |
| `secureMetadata` | `[String: Any]`            | `[:]`                          | Never shown in the chat UI; available to actions               |
| `darkMode`       | `Bool`                     | `false`                        | Show the chat in dark mode                                     |
| `animation`      | `.none`, `.slide`, `.fade` | `.none`                        | How the chat appears and goes away (RN's `modalAnimationType`) |

Values in `agentVariables`, `metadata` and `secureMetadata` are sent as JSON, converted the way `JSON.stringify` would: a `Date` becomes an ISO 8601 string, a `URL` its absolute string, and a non-finite number `null`. A key holding any other non-JSON value is dropped.

## Callbacks

Set these properties on your `StradaChat`.

| Property       | Type                                | Description                                                                                          |
| -------------- | ----------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `onReady`      | `() -> Void`                        | Called when the chat is ready, and the floating button too when it's shown                           |
| `onMinimize`   | `() -> Void`                        | Called when the user minimizes the chat. Not called for your own `close()`                           |
| `getUserToken` | `(String?) async throws -> String?` | Returns a chat session token from your backend, or `nil` when there is none                          |
| `onLinkTap`    | `(URL) -> Void`                     | Receives links tapped in the chat. Without it, the system opens them. Set it before opening the chat |

## Methods

### `showButton()`

Adds the floating chat button to the bottom-right of your app's window. Call it once your UI is on screen. It does nothing when the button is already shown.

### `hideButton()`

Removes the floating chat button, for example on sign-in or payment screens. `showButton()` adds it back. Releasing your `StradaChat` also removes it.

### `open(agentId:)`

Opens the chat. Pass a different `agentId` to switch agents: an open chat reloads in place with the new agent, and later opens keep using it. With a `deploymentId`, the deployment picks the agent and `agentId` is ignored.

```swift
strada.open()
strada.open(agentId: "claims_agent_id")
```

### `close()`

Closes the chat. The conversation isn't ended, so opening the chat again picks it back up.

### `toggle()`

Opens the chat if it's closed and closes it if it's open. `isOpen` tells you which.

### `setMetadata(_:)`

Merges into the metadata. The new values apply to the next chat, not one already in progress.

```swift
strada.setMetadata(["plan": "Premium", "signupDate": Date()])
```

### `setAgentVariables(_:)`

Merges into the agent variables. The widget receives them the next time the chat opens.

### `setSecureMetadata(_:)`

Merges into the secure metadata. The widget receives it the next time the chat opens.

### `setDarkMode(_:)`

Switches the chat between light and dark mode, including a chat that's already open.

### `subscribeEvent(_:handler:)`

Calls `handler` each time the widget sends the event, and returns an ID for `unsubscribeEvent(_:)`. Subscribing to a prefix such as `strada:chat` also receives every `strada:chat:…` event; `context.eventKey` says which one fired. Handlers run in the order they were subscribed.

```swift
let id = strada.subscribeEvent(StradaEvent.chatMinimize) { data, context in
    print("Received \(context.eventKey)")
}
```

### `unsubscribeEvent(_:)`

Stops calling the handler registered under that ID.

## Events

`StradaEvent` names the events the widget sends.

| Event                  | Constant                   | Data              | Description                                                    |
| ---------------------- | -------------------------- | ----------------- | -------------------------------------------------------------- |
| `strada:ready`         | `StradaEvent.ready`        | `isLoaded`        | The chat is ready, and the floating button too when it's shown |
| `strada:chat:minimize` | `StradaEvent.chatMinimize` | none              | The user minimized the chat                                    |
| `strada:button:resize` | `StradaEvent.buttonResize` | `width`, `height` | The floating button drew at a new size                         |

## Advanced Usage

### With Chat Session Tokens

For a chat deployment that requires a token, return one from your backend. The chat ID is `nil` for a new chat, and set to resume a saved chat or replace an expired token (tokens last 1 hour). Your backend gets the token from `POST /api/chat-deployments/{deploymentId}/sessions` with your organization API key, and checks that the signed-in user owns the chat before passing a `chatId`. The widget waits up to 5 seconds; returning `nil` or throwing gives it no token.

```swift
strada.getUserToken = { chatId in try await api.chatSessionToken(chatId) }
```

### With Custom Metadata and Agent Variables

```swift
let strada = StradaChat(settings: .init(
    deploymentId: "your_deployment_id",
    agentVariables: ["screenName": "checkout"],
    metadata: ["userId": "12345", "plan": "Premium"],
    secureMetadata: ["internalUserId": "user_123"]
))
```

### With Your Own Chat Button

Don't call `showButton()`, and open the chat from your own UI.

```swift
let strada = StradaChat(settings: .init(deploymentId: "your_deployment_id"))

strada.open()
```

### Deep Links

Links in the chat arrive in `onLinkTap`. Route your own and let the system open the rest. The chat stays open, so close it first when a link leads elsewhere in your app.

```swift
strada.onLinkTap = { url in
    guard url.host == "app.example.com" else { return UIApplication.shared.open(url) }
    strada.close()
    router.open(url)
}
```

The widget only keeps `http(s)` and `mailto` links in messages, so use `https` URLs for deep links.

### Following the System Appearance

```swift
strada.setDarkMode(traitCollection.userInterfaceStyle == .dark)
```

### Event Handling

```swift
let id = strada.subscribeEvent("strada:chat") { data, context in
    analytics.track(context.eventKey, properties: data)
}

strada.unsubscribeEvent(id)
```

## Chat Persistence

The chat is kept on the device, so closing it, or quitting and relaunching the app, picks the conversation back up.

## Loading and Errors

If the chat can't load (no connection, an error page, or no response within 15 seconds), the SDK shows a native screen with Retry and Close. Close works like minimize and calls `onMinimize`.

## Chat Attachments

If your chats hand off to human agents in Zendesk, users can attach files in the chat, including taking a photo with the camera. Add `NSCameraUsageDescription` to your app's `Info.plist`; iOS stops an app that opens the camera without it.

```xml
<key>NSCameraUsageDescription</key>
<string>Take photos to share in chat.</string>
```

## Example App

`StradaExample/` is a SwiftUI app that uses the SDK the way the snippets above do. Open `StradaExample/StradaExample.xcodeproj`, set your organization and agent IDs in `SupportChat.swift`, and run it.

## Development

Open `Package.swift` in Xcode, or build and test from the command line:

```bash
xcodebuild test -scheme StradaChat -destination 'platform=iOS Simulator,name=iPhone 17'
```
