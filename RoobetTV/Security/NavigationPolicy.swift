import Foundation

/// Decides what may load. Subresources (scripts, images, API calls) never pass through here.
struct NavigationPolicy {
    /// Exact hosts, no wildcards. www only redirects to the bare domain.
    var allowedHosts: Set<String> = ["roobet.com", "www.roobet.com"]

    static let home = URL(string: "https://roobet.com")!

    func allowsMainFrame(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.port == nil || url.port == 443,
              var host = url.host(percentEncoded: false)?.lowercased() else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        return allowedHosts.contains(host)
    }

    /// Games, Cloudflare checks and payment widgets are third-party iframes, so any https page may load there.
    func allowsSubframe(_ url: URL) -> Bool {
        ["https", "about", "blob", "data"].contains(url.scheme?.lowercased() ?? "")
    }
}
