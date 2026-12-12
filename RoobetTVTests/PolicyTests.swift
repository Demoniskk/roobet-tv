import XCTest
@testable import RoobetTV

final class PolicyTests: XCTestCase {
    func testMainFrame() {
        let policy = NavigationPolicy()
        for url in ["https://roobet.com", "https://ROOBET.com/casino?x=1", "https://roobet.com:443/", "https://roobet.com./", "https://www.roobet.com/"] {
            XCTAssertTrue(policy.allowsMainFrame(URL(string: url)!), url)
        }
        for url in ["http://roobet.com", "https://roobet.com:8443", "https://evil.com", "https://roobet.com.evil.com", "https://notroobet.com",
                    "https://roobet.com@evil.com", "https://evil.com/roobet.com", "https://other.roobet.com", "https://xn--robet-jua.com",
                    "tel:123", "itms-apps://x", "about:blank", "data:text/html,x", "javascript:1"] {
            XCTAssertFalse(policy.allowsMainFrame(URL(string: url)!), url)
        }
    }

    func testSubframe() {
        let policy = NavigationPolicy()
        XCTAssertTrue(policy.allowsSubframe(URL(string: "https://challenges.cloudflare.com/x")!))
        XCTAssertTrue(policy.allowsSubframe(URL(string: "about:srcdoc")!))
        for url in ["tel:123", "itms-apps://x", "metamask://x", "http://evil.com"] {
            XCTAssertFalse(policy.allowsSubframe(URL(string: url)!), url)
        }
    }

    func testSessionSurvivesSaveAndLoad() {
        let store = SessionStore(service: "RoobetTV.tests")
        let cookie = { (name: String, age: TimeInterval) in
            HTTPCookie(properties: [.name: name, .value: "v", .domain: "roobet.com", .path: "/", .secure: "TRUE", .expires: Date(timeIntervalSinceNow: age)])!
        }
        XCTAssertTrue(store.save([cookie("old", -60), cookie("login", 3600)]))
        XCTAssertTrue(store.save([cookie("old", -60), cookie("login", 3600)]), "updating an existing entry")
        XCTAssertEqual(store.load().map(\.name), ["login"])
    }
}
