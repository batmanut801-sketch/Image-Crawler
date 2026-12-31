//
//  SafariView.swift
//  Image Crawler
//
//  The in-app browser: pages open inside the app in a Safari view controller.
//

import SwiftUI
import SafariServices

struct BrowserTarget: Identifiable, Hashable {
    let url: URL

    var id: String { url.absoluteString }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = false
        configuration.barCollapsingEnabled = true
        return SFSafariViewController(url: url, configuration: configuration)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
