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
    let solveCaptcha: (CaptchaChallenge, String) async -> CaptchaSolution?
    let onCaptchaApplyFailed: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: CaptchaPageScript.messageHandlerName)
        userContentController.addUserScript(
            WKUserScript(
                source: CaptchaPageScript.source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        configuration.userContentController = userContentController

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

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: AmazonSignInWebView

        private var loadedReloadToken: UUID?
        private var hasCaptured = false
        private var hasReportedFailure = false
        private var isSolvingCaptcha = false
        private var lastHandledCaptchaSignature: String?

        init(parent: AmazonSignInWebView) {
            self.parent = parent
        }

        func loadIfNeeded(webView: WKWebView) {
            guard loadedReloadToken != parent.reloadToken else { return }
            loadedReloadToken = parent.reloadToken
            hasCaptured = false
            hasReportedFailure = false
            isSolvingCaptcha = false
            lastHandledCaptchaSignature = nil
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

        // MARK: - CAPTCHA messages

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == CaptchaPageScript.messageHandlerName,
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String,
                  type == "challenge",
                  !hasCaptured,
                  !isSolvingCaptcha,
                  let webView = message.webView,
                  let challenge = CaptchaChallenge(message: body, fallbackPageURL: webView.url ?? parent.signInURL) else {
                return
            }

            let signature = (body["signature"] as? String)
                ?? "\(challenge.kind.rawValue)|\(challenge.pageURL.absoluteString)"
            guard signature != lastHandledCaptchaSignature else { return }

            lastHandledCaptchaSignature = signature
            isSolvingCaptcha = true

            Task { @MainActor [weak self, weak webView] in
                guard let self, let webView else { return }
                let cookieHeader = await self.cookieHeader(from: webView)
                let solution = await self.parent.solveCaptcha(challenge, cookieHeader)
                defer { self.isSolvingCaptcha = false }
                guard let solution, !self.hasCaptured else { return }

                let applied = await self.applyCaptchaSolution(solution, kind: challenge.kind, on: webView)
                if applied {
                    if challenge.kind != .imageText {
                        self.verifySiteKeyCaptchaCleared(on: webView)
                    }
                } else {
                    self.parent.onCaptchaApplyFailed(
                        "Flexbot solved the CAPTCHA but couldn't place the answer on Amazon's page. Complete it manually or try again."
                    )
                }
            }
        }

        private func cookieHeader(from webView: WKWebView) async -> String {
            await withCheckedContinuation { continuation in
                webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    let header = cookies
                        .filter { Self.isAmazonCookieDomain($0.domain) }
                        .map { "\($0.name)=\($0.value)" }
                        .joined(separator: "; ")
                    continuation.resume(returning: header)
                }
            }
        }

        private func applyCaptchaSolution(
            _ solution: CaptchaSolution,
            kind: CaptchaChallengeKind,
            on webView: WKWebView
        ) async -> Bool {
            let payload: [String: Any] = [
                "kind": kind.rawValue,
                "value": solution.value
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: payload),
                  let json = String(data: data, encoding: .utf8) else {
                return false
            }

            do {
                let result = try await webView.evaluateJavaScript("window.__flexbotApplyCaptchaSolution(\(json))")
                if let bool = result as? Bool {
                    return bool
                }
                if let number = result as? NSNumber {
                    return number.boolValue
                }
                return false
            } catch {
                return false
            }
        }

        private func verifySiteKeyCaptchaCleared(on webView: WKWebView) {
            Task { @MainActor [weak self, weak webView] in
                try? await Task.sleep(for: .seconds(5))
                guard let self, let webView, !self.hasCaptured else { return }

                do {
                    let result = try await webView.evaluateJavaScript(
                        "window.__flexbotCaptchaStillPresent ? window.__flexbotCaptchaStillPresent() : false"
                    )
                    let stillPresent = (result as? Bool) ?? (result as? NSNumber)?.boolValue ?? false
                    if stillPresent {
                        self.parent.onCaptchaApplyFailed(
                            "The solver answered the CAPTCHA, but Amazon is still showing it. Complete it manually or try again."
                        )
                    }
                } catch {
                    // The page moved on, so the challenge is no longer blocking the flow.
                }
            }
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

        private static func isAmazonCookieDomain(_ rawDomain: String) -> Bool {
            var domain = rawDomain.lowercased()
            if domain.hasPrefix(".") {
                domain.removeFirst()
            }
            return domain == "amazon.com" || domain.hasSuffix(".amazon.com")
        }

        private func captureCookies(from webView: WKWebView, token: String) {
            parent.onLoadingChange(false)
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                let header = cookies
                    .filter { Self.isAmazonCookieDomain($0.domain) }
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
