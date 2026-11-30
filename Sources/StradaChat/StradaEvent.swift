/// Keys of the events the widget sends. Subscribe with `StradaChat.subscribeEvent(_:handler:)`.
public enum StradaEvent {
    /// The chat has loaded, and the floating button too when it's shown. Data: `isLoaded`.
    public static let ready = "strada:ready"
    /// The floating button drew at a new size. Data: `width`, `height`.
    public static let buttonResize = "strada:button:resize"
    public static let chatMinimize = "strada:chat:minimize"
}

/// Passed to an event handler with the event's data.
public struct StradaEventContext {
    /// The event's full key, which tells events apart in a handler subscribed to a prefix like `strada:chat`.
    public let eventKey: String
}
