//
//  AmazonSignInWebView.swift
//  Flexbot
//
//  A non-persistent WKWebView that watches for Amazon's maplanding redirect and captures the one-time registration token.
//

import SwiftUI
import UIKit
import WebKit

struct AmazonSignInWebView: UIViewRepresentable {
    let signInURL: URL
    let reloadToken: UUID
    let onResult: (AmazonSignInResult) -> Void
    let onFailure: (String) -> Void
    let onLoadingChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        webView.backgroundColor = .white
        webView.scrollView.backgroundColor = .white
        context.coordinator.loadIfNeeded(webView: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.loadIfNeeded(webView: webView)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: AmazonSignInWebView

        private var loadedReloadToken: UUID?
        private var hasCaptured = false
        private var hasReportedFailure = false

        init(parent: AmazonSignInWebView) {
            self.parent = parent
        }

        func loadIfNeeded(webView: WKWebView) {
            guard loadedReloadToken != parent.reloadToken else { return }
            loadedReloadToken = parent.reloadToken
            hasCaptured = false
            hasReportedFailure = false
            webView.load(URLRequest(url: parent.signInURL))
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            if let token = Self.registrationToken(from: url) {
                decisionHandler(.cancel)
                guard !hasCaptured else { return }
                hasCaptured = true
                captureCookies(from: webView, token: token)
                return
            }

            if let scheme = url.scheme?.lowercased(), scheme != "http", scheme != "https" {
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            if !hasCaptured {
                parent.onLoadingChange(true)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if !hasCaptured {
                parent.onLoadingChange(false)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            handle(error)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        static func registrationToken(from url: URL) -> String? {
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                return nil
            }

            if let value = components.queryItems?
                .first(where: { $0.name == "openid.oa2.access_token" })?
                .value,
               !value.isEmpty {
                return value
            }

            if let fragment = components.fragment,
               let fragmentComponents = URLComponents(string: "?\(fragment)"),
               let value = fragmentComponents.queryItems?
                .first(where: { $0.name == "openid.oa2.access_token" })?
                .value,
               !value.isEmpty {
                return value
            }

            return nil
        }

        private func captureCookies(from webView: WKWebView, token: String) {
            parent.onLoadingChange(false)
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                let header = cookies
                    .filter { $0.domain.contains("amazon.com") }
                    .map { "\($0.name)=\($0.value)" }
                    .joined(separator: "; ")

                DispatchQueue.main.async {
                    guard let self else { return }
                    self.parent.onResult(
                        AmazonSignInResult(registrationToken: token, cookieHeader: header)
                    )
                }
            }
        }

        private func handle(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            guard !hasCaptured, !hasReportedFailure else { return }
            hasReportedFailure = true
            parent.onLoadingChange(false)
            parent.onFailure(FlexAPIError.friendlyMessage(for: error))
        }
    }
}
