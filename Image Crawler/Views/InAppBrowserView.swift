//
//  InAppBrowserView.swift
//  Image Crawler
//
//  The app's own in-app browser: pages open inside the app in a WKWebView,
//  which shares the app's web data store, so its cookies are the same ones
//  the crawler's start page step reads.
//

import SwiftUI
import WebKit

struct BrowserTarget: Identifiable, Hashable {
    let url: URL

    var id: String { url.absoluteString }
}

struct InAppBrowserView: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var browser = BrowserModel()

    var body: some View {
        NavigationStack {
            BrowserWebView(model: browser, initialURL: url)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if browser.isLoading {
                        ProgressView()
                            .progressViewStyle(.linear)
                    }
                }
                .navigationTitle(titleText)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button {
                            browser.goBack()
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .disabled(!browser.canGoBack)
                        .accessibilityLabel("Back")

                        Spacer(minLength: 0)

                        Button {
                            browser.goForward()
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .disabled(!browser.canGoForward)
                        .accessibilityLabel("Forward")

                        Spacer(minLength: 0)

                        Button {
                            browser.reload()
                        } label: {
                            Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
                        }
                        .accessibilityLabel(browser.isLoading ? "Stop loading" : "Reload")
                    }
                }
        }
    }

    private var titleText: String {
        if !browser.title.isEmpty {
            return browser.title
        }
        return browser.currentURL?.host ?? url.host ?? "Browser"
    }
}

final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var title = ""
    @Published var isLoading = true
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var currentURL: URL?

    weak var webView: WKWebView?

    func load(_ url: URL) {
        guard let webView else { return }
        webView.load(URLRequest(url: url))
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reload() {
        guard let webView else { return }
        if webView.isLoading {
            webView.stopLoading()
        } else {
            webView.reload()
        }
    }

    private func updateState(_ webView: WKWebView) {
        title = webView.title ?? ""
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        currentURL = webView.url
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        updateState(webView)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        updateState(webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateState(webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        updateState(webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        updateState(webView)
    }

    /// Links that ask for a new window open in the same browser instead.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

private struct BrowserWebView: UIViewRepresentable {
    @ObservedObject var model: BrowserModel
    let initialURL: URL

    func makeCoordinator() -> BrowserModel {
        model
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        context.coordinator.webView = view
        context.coordinator.load(initialURL)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
