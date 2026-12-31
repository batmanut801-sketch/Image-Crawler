//
//  FirstPageBrowserView.swift
//  Image Crawler
//
//  Opens a crawl's first page in a browser inside the app so the site can set
//  its cookies before the crawler starts.
//

import SwiftUI
import WebKit

struct FirstPageRequest: Identifiable {
    let id = UUID()
    let url: URL
    let hosts: [String]
    let userAgent: String

    /// A request for the first page gate, or nil when the setting is off or
    /// there is no address to open.
    static func make(urls: [URL], settings: CrawlSettings) -> FirstPageRequest? {
        guard settings.openStartPageFirst, let first = urls.first else { return nil }
        var seen = Set<String>()
        let hosts = urls.compactMap { $0.host?.lowercased() }.filter { !$0.isEmpty && seen.insert($0).inserted }
        return FirstPageRequest(url: first, hosts: hosts, userAgent: settings.userAgent)
    }
}

struct FirstPageBrowserView: View {
    let request: FirstPageRequest
    let onFinish: (Bool) -> Void

    @State private var isLoading = true
    @State private var isFinishing = false
    @State private var holder = FirstPageWebHolder()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("Wait for the page to load. The crawler uses the cookies the site sets, then the crawl starts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                FirstPageWebView(url: request.url, userAgent: request.userAgent, holder: holder, isLoading: $isLoading)
                if isLoading {
                    ProgressView()
                        .padding(.vertical, 8)
                }
            }
            .navigationTitle(request.url.host ?? "Start page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        onFinish(false)
                    }
                    .disabled(isFinishing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        finish()
                    }
                    .disabled(isFinishing)
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func finish() {
        guard !isFinishing else { return }
        isFinishing = true
        let hosts = request.hosts
        let webView = holder.webView
        Task { @MainActor in
            // Pages that set their cookies from JavaScript keep them out of the
            // web view's cookie store for a moment, so read document.cookie too.
            var scriptCookies = ""
            if let webView,
               let value = try? await webView.evaluateJavaScript("document.cookie"),
               let text = value as? String {
                scriptCookies = text
            }
            _ = await AntiBot.importCookies(forHosts: hosts, documentCookie: scriptCookies)
            isFinishing = false
            onFinish(true)
        }
    }
}

/// Keeps a reference to the browser's web view so its page can be asked for
/// the cookies it set in JavaScript when the crawl is about to start.
final class FirstPageWebHolder {
    weak var webView: WKWebView?
}

private struct FirstPageWebView: UIViewRepresentable {
    let url: URL
    let userAgent: String
    let holder: FirstPageWebHolder
    @Binding var isLoading: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: configuration)
        holder.webView = view
        view.customUserAgent = userAgent
        view.navigationDelegate = context.coordinator
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        view.load(request)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: FirstPageWebView

        init(_ parent: FirstPageWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
        }
    }
}
