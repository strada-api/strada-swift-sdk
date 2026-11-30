import Foundation
@testable import StradaChat
import XCTest

final class StradaChatSettingsTests: XCTestCase {
    func testKeepsJSONValues() {
        let values: [String: Any] = ["name": "Jamie", "age": 42, "score": 1.5, "premium": true, "nothing": NSNull()]

        let converted = StradaChatSettings.jsonCompatible(values)

        XCTAssertEqual(converted as NSDictionary, values as NSDictionary)
    }

    func testConvertsValuesLikeJSONStringify() {
        let values: [String: Any] = [
            "date": Date(timeIntervalSince1970: 1_700_000_000.5),
            "url": URL(string: "https://example.com/a?b=c")!,
            "infinite": Double.infinity,
            "notANumber": Double.nan
        ]

        let converted = StradaChatSettings.jsonCompatible(values)

        XCTAssertEqual(converted["date"] as? String, "2023-11-14T22:13:20.500Z")
        XCTAssertEqual(converted["url"] as? String, "https://example.com/a?b=c")
        XCTAssertTrue(converted["infinite"] is NSNull)
        XCTAssertTrue(converted["notANumber"] is NSNull)
    }

    func testConvertsNestedValuesAndDropsOnlyUnconvertibleKeys() throws {
        struct Unconvertible {}
        let values: [String: Any] = [
            "kept": "yes",
            "dropped": Unconvertible(),
            "nested": ["date": Date(timeIntervalSince1970: 0), "dropped": Unconvertible()],
            "list": [1, Unconvertible(), [URL(string: "https://example.com")!]]
        ]

        let converted = StradaChatSettings.jsonCompatible(values)

        XCTAssertTrue(JSONSerialization.isValidJSONObject(converted))
        let json = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: converted, options: .sortedKeys))
        let expected: [String: Any] = [
            "kept": "yes",
            "nested": ["date": "1970-01-01T00:00:00.000Z"],
            "list": [1, NSNull(), ["https://example.com"]]
        ]
        XCTAssertEqual(json as? NSDictionary, expected as NSDictionary)
    }

    func testSettingsConvertTheirValues() {
        let settings = StradaChatSettings(
            organizationId: "org",
            agentId: "agent",
            agentVariables: ["since": Date(timeIntervalSince1970: 0)],
            metadata: ["site": URL(string: "https://example.com")!],
            secureMetadata: ["limit": Double.infinity]
        ).withJSONValues

        XCTAssertEqual(settings.agentVariables["since"] as? String, "1970-01-01T00:00:00.000Z")
        XCTAssertEqual(settings.metadata["site"] as? String, "https://example.com")
        XCTAssertTrue(settings.secureMetadata["limit"] is NSNull)
    }

    func testWidgetPageUrl() {
        let settings = StradaChatSettings(organizationId: "org-1", agentId: "agent-1")

        XCTAssertEqual(
            settings.widgetPageUrl(mode: "chat").absoluteString,
            "https://widget.getstrada.com?organizationId=org-1&agentId=agent-1&mode=chat"
        )
    }

    func testWidgetPageUrlWithDeployment() {
        let settings = StradaChatSettings(deploymentId: "dep-1")

        XCTAssertEqual(settings.widgetPageUrl(mode: "button").absoluteString, "https://widget.getstrada.com?deploymentId=dep-1&mode=button")
    }

    func testWidgetPageUrlEncodesValuesLikeURLSearchParams() throws {
        let settings = StradaChatSettings(organizationId: "a+b&c=d e", agentId: "agent")

        let url = settings.widgetPageUrl(mode: "button")

        XCTAssertEqual(url.query, "organizationId=a%2Bb%26c%3Dd%20e&agentId=agent&mode=button")
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "organizationId" }?.value, "a+b&c=d e")
    }

    func testWidgetPageUrlKeepsAndReplacesExistingQuery() {
        let settings = StradaChatSettings(
            organizationId: "org",
            agentId: "agent",
            widgetUrl: URL(string: "https://widget.example.com/path?theme=a%2Bb&mode=old")!
        )

        XCTAssertEqual(
            settings.widgetPageUrl(mode: "chat").absoluteString,
            "https://widget.example.com/path?theme=a%2Bb&organizationId=org&agentId=agent&mode=chat"
        )
    }
}
