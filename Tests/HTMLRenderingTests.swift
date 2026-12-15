import SwiftUI
import Testing
import WebKit
@testable import ianautomat

@MainActor @Test func htmlLoadsInAnOfflineWebView() async throws {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = UIHostingController(rootView: HTMLPage(html: "<h1>Offline document</h1>"))
    window.isHidden = false
    defer { window.isHidden = true; window.rootViewController = nil }
    func webView(in view: UIView) -> WKWebView? {
        if let web = view as? WKWebView { return web }
        return view.subviews.lazy.compactMap { webView(in: $0) }.first
    }
    var text = ""
    for _ in 0..<150 {
        if let web = webView(in: window) {
            #expect(!web.configuration.defaultWebpagePreferences.allowsContentJavaScript)
            text = (try? await web.evaluateJavaScript("document.body.innerText")) as? String ?? ""
            if text.contains("Offline document") { break }
        }
        try await Task.sleep(for: .milliseconds(100))
    }
    #expect(text.contains("Offline document"))
}
