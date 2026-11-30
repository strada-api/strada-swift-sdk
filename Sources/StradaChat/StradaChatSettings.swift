import Foundation

/// What `StradaChat` sends to the widget. Mirrors the React Native SDK's `StradaWidget` props.
public struct StradaChatSettings {
    /// How the chat appears and goes away (the React Native SDK's `modalAnimationType`).
    public enum Animation {
        case none
        /// Slides up from the bottom.
        case slide
        case fade
    }

    /// A chat deployment picks the organization, agent, version and environment.
    public var deploymentId: String?
    public var organizationId: String?
    public var agentId: String?
    public var widgetUrl: URL
    /// Values are sent as JSON, converted the way `JSON.stringify` would: a `Date` becomes an ISO 8601
    /// string, a `URL` its absolute string, and a non-finite number null. A key with any other value is dropped.
    public var agentVariables: [String: Any]
    public var metadata: [String: Any]
    public var secureMetadata: [String: Any]
    public var darkMode: Bool
    public var animation: Animation

    public init(
        organizationId: String,
        agentId: String,
        widgetUrl: URL = URL(string: "https://widget.getstrada.com")!,
        agentVariables: [String: Any] = [:],
        metadata: [String: Any] = [:],
        secureMetadata: [String: Any] = [:],
        darkMode: Bool = false,
        animation: Animation = .none
    ) {
        self.organizationId = organizationId
        self.agentId = agentId
        self.widgetUrl = widgetUrl
        self.agentVariables = agentVariables
        self.metadata = metadata
        self.secureMetadata = secureMetadata
        self.darkMode = darkMode
        self.animation = animation
    }

    public init(
        deploymentId: String,
        widgetUrl: URL = URL(string: "https://widget.getstrada.com")!,
        agentVariables: [String: Any] = [:],
        metadata: [String: Any] = [:],
        secureMetadata: [String: Any] = [:],
        darkMode: Bool = false,
        animation: Animation = .none
    ) {
        self.deploymentId = deploymentId
        self.widgetUrl = widgetUrl
        self.agentVariables = agentVariables
        self.metadata = metadata
        self.secureMetadata = secureMetadata
        self.darkMode = darkMode
        self.animation = animation
    }

    // Everything reaches the widget as JSON; one Date or URL left in would make every message to it fail
    static func jsonCompatible(_ values: [String: Any]) -> [String: Any] {
        values.compactMapValues(jsonValue)
    }

    // nil for a value JSON.stringify would leave out of an object (and write as null in an array)
    private static func jsonValue(_ value: Any) -> Any? {
        switch value {
        case is String, is NSNull:
            return value
        case let number as NSNumber:
            return number.doubleValue.isFinite ? value : NSNull()
        case let date as Date:
            return date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        case let url as URL:
            return url.absoluteString
        case let array as [Any]:
            return array.map { jsonValue($0) ?? NSNull() }
        case let dictionary as [String: Any]:
            return jsonCompatible(dictionary)
        default:
            return nil
        }
    }

    var withJSONValues: StradaChatSettings {
        var settings = self
        settings.agentVariables = Self.jsonCompatible(agentVariables)
        settings.metadata = Self.jsonCompatible(metadata)
        settings.secureMetadata = Self.jsonCompatible(secureMetadata)
        return settings
    }

    /// widget-app renders the floating button (`button`) or the full chat (`chat`)
    func widgetPageUrl(mode: String) -> URL {
        // URLQueryItem leaves +, & and = as they are, which the widget would read as a space or a separator
        let valueAllowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&="))
        let pageValues = [("organizationId", organizationId), ("agentId", agentId), ("deploymentId", deploymentId), ("mode", mode)]
        let pageItems = pageValues.compactMap { name, value in
            value.map { URLQueryItem(name: name, value: $0.addingPercentEncoding(withAllowedCharacters: valueAllowed)) }
        }
        var components = URLComponents(url: widgetUrl, resolvingAgainstBaseURL: false)!
        // Keeps any query a custom widgetUrl already has, like the React Native SDK's searchParams.set
        let existingItems = (components.percentEncodedQueryItems ?? []).filter { item in !pageItems.contains { $0.name == item.name } }
        components.percentEncodedQueryItems = existingItems + pageItems
        return components.url!
    }
}
