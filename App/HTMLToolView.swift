import AVKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct HTMLToolView: View {
    let artifact: Artifact
    let screenshot: GoalScreenshot?
    @State private var showingOriginal = false
    @State private var pickingMedia = false
    @State private var player: AVPlayer?
    @State private var localMedia: URL?
    @State private var mediaTask: Task<Void, Never>?
    @State private var mediaError = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if showingOriginal, let screenshot, let image = UIImage(data: screenshot.jpeg) {
                    Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Attached screenshot")
                }
                HTMLPage(html: artifact.body)
            }
            if let player {
                VideoPlayer(player: player).frame(height: 220)
            }
            if mediaError { Text("Could not open this media file.").font(.footnote).padding(8) }
        }
        .navigationTitle(artifact.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if screenshot != nil {
                    Button("Show screenshot behind document", systemImage: showingOriginal ? "photo.fill" : "photo") {
                        showingOriginal.toggle()
                    }.labelStyle(.iconOnly)
                }
                Button("Attach media", systemImage: "paperclip") { pickingMedia = true }
                    .labelStyle(.iconOnly)
                ShareLink(item: artifact.body) {
                    Label("Share tool", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                }
            }
        }
        .fileImporter(isPresented: $pickingMedia, allowedContentTypes: [.mpeg4Movie, .quickTimeMovie, .mp3, .wav, .mpeg4Audio]) { result in
            mediaTask?.cancel()
            mediaTask = Task {
                do {
                    let url = try result.get()
                    let copy = try await Self.copyMedia(url)
                    guard !Task.isCancelled else {
                        try? FileManager.default.removeItem(at: copy)
                        return
                    }
                    cleanup()
                    localMedia = copy
                    player = AVPlayer(url: copy)
                    mediaError = false
                } catch { if !Task.isCancelled { mediaError = true } }
            }
        }
        .onDisappear { mediaTask?.cancel(); cleanup() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            player?.pause()
        }
    }

    private static func copyMedia(_ url: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            guard url.isFileURL else { throw AppError.storage }
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard (1...500_000_000).contains(size) else { throw AppError.storage }
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension(url.pathExtension)
            do {
                try FileManager.default.copyItem(at: url, to: copy)
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: copy.path)
                return copy
            } catch {
                try? FileManager.default.removeItem(at: copy)
                throw error
            }
        }.value
    }

    private func cleanup() {
        player?.pause()
        player = nil
        if let localMedia { try? FileManager.default.removeItem(at: localMedia) }
        localMedia = nil
    }
}

struct HTMLPage: UIViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.allowsLinkPreview = false
        view.navigationDelegate = context.coordinator
        view.accessibilityIdentifier = "html-document"
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        let coordinator = context.coordinator
        // Network blocking also covers CSS resources and nested subresource loads.
        let rules = #"[{"trigger":{"url-filter":"^[a-zA-Z][a-zA-Z0-9+.-]*://"},"action":{"type":"block"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "ianautomat-offline-document", encodedContentRuleList: rules
        ) { [weak view, weak coordinator] list, _ in
            guard let view, let coordinator, coordinator.html == html, let list else { return }
            view.configuration.userContentController.add(list)
            guard (try? HTMLDocument.validate(html)) != nil else { return }
            view.loadHTMLString(HTMLDocument.wrap(html), baseURL: nil)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var html: String?
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
        }
    }
}
