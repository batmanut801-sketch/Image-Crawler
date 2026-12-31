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
    let urls: [URL]
    let userAgent: String

    var hosts: [String] {
        urls.compactMap { $0.host?.lowercased() }.filter { !$0.isEmpty }
    }

    /// A request for the first page gate, or nil when the setting is off or
    /// there is no address to open.
    static func make(urls: [URL], settings: CrawlSettings) -> FirstPageRequest? {
        guard settings.openStartPageFirst, let first = urls.first else { return nil }
        return FirstPageRequest(urls: [first], userAgent: settings.userAgent)
    }
}

struct FirstPageBrowserView: View {
    let request: FirstPageRequest
    let onFinish: (Bool) -> Void

    @State private var isLoading = true
    @State private var isFinishing = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("Wait for the page to load. The crawler uses the cookies the site sets, then the crawl starts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                FirstPageWebView(url: request.urls[0], userAgent: request.userAgent, isLoading: $isLoading)
                if isLoading {
                    ProgressView()
                        .padding(.vertical, 8)
                }
            }
            .navigationTitle(request.urls[0].host ?? "Start page")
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
        Task { @MainActor in
            _ = await AntiBot.importCookies(forHosts: hosts)
            isFinishing = false
            onFinish(true)
        }
    }
}

private struct FirstPageWebView: UIViewRepresentable {
    let url: URL
    let userAgent: String
    @Binding var isLoading: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: configuration)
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
