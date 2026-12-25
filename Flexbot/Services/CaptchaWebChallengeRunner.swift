//
//  CaptchaWebChallengeRunner.swift
//  Flexbot
//
//  Loads Amazon's verification page in a hidden WKWebView, hands the detected challenge to the solver,
//  places the answer back into the page and waits for Amazon's completion redirect.
//

import Foundation
import UIKit
import WebKit

struct CaptchaWebCompletion: Equatable {
    let finalURL: URL
    let lastChallengeKind: CaptchaChallengeKind?
    let fallbackToken: String?
}

enum CaptchaWebRunnerError: LocalizedError, Equatable {
    case pageMissing
    case timedOutWaitingForChallenge
    case timedOutWaitingForCompletion
    case applyFailed
    case unsupportedChallenge(String)
    case navigationFailed(String)

    var errorDescription: String? {
        switch self {
        case .pageMissing:
            "Amazon didn't provide a verification page to open."
        case .timedOutWaitingForChallenge:
            "Amazon's verification page didn't show a CAPTCHA Flexbot recognizes. Try again or complete it in the Amazon app."
        case .timedOutWaitingForCompletion:
            "The CAPTCHA was solved, but Amazon didn't finish verification. Tap Retry to get a fresh challenge."
        case .applyFailed:
            "Flexbot solved the CAPTCHA but couldn't place the answer on Amazon's page. Tap Retry."
        case .unsupportedChallenge(let message), .navigationFailed(let message):
            message
        }
    }
}

enum CaptchaCookieParser {
    /// Converts a raw `Cookie` header into HTTPCookie objects scoped to the given domain.
    static func cookies(fromHeader header: String, domain: String = ".amazon.com") -> [HTTPCookie] {
        guard !header.isEmpty else { return [] }
        var cookies: [HTTPCookie] = []
        for part in header.split(separator: ";") {
            let pair = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let equals = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<equals]).trimmingCharacters(in: .whitespacesAndNewlines)
            var value = String(pair[pair.index(after: equals)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: name,
                .value: value,
                .domain: domain,
                .path: "/",
                .version: 0
            ]
            if name.hasPrefix("__Secure-") || name.hasPrefix("__Host-") {
                properties[.secure] = "TRUE"
            }
            if let cookie = HTTPCookie(properties: properties) {
                cookies.append(cookie)
            }
        }
        return cookies
    }
}

@MainActor
final class CaptchaWebChallengeRunner: NSObject {
    private enum Event {
        case challenge(CaptchaChallenge)
        case completed(URL)
    }

    private var webView: WKWebView?
    private var hostWindow: UIWindow?
    private var pageURL: URL?
    private var solve: ((CaptchaChallenge) async throws -> CaptchaSolution)?

    private var detectedChallenge: CaptchaChallenge?
    private var completedURL: URL?
    private var lastNavigationURL: URL?
    private var lastError: CaptchaWebRunnerError?
    private var lastAcceptedSignature: String?

    private let detectionTimeout: TimeInterval
    private let completionTimeout: TimeInterval
    private let maxRounds: Int

    init(
        detectionTimeout: TimeInterval = 20,
        completionTimeout: TimeInterval = 20,
        maxRounds: Int = 2
    ) {
        self.detectionTimeout = detectionTimeout
        self.completionTimeout = completionTimeout
        self.maxRounds = maxRounds
    }

    func run(
        pageURL: URL,
        cookieHeader: String,
        solve: @escaping (CaptchaChallenge) async throws -> CaptchaSolution
    ) async throws -> CaptchaWebCompletion {
        guard pageURL.scheme?.lowercased() == "https" || pageURL.scheme?.lowercased() == "http" else {
            throw CaptchaWebRunnerError.pageMissing
        }

        self.pageURL = pageURL
        self.solve = solve
        defer { cleanup() }

        try await prepareWebView(pageURL: pageURL, cookieHeader: cookieHeader)

        var pendingEvent: Event?
        var lastKind: CaptchaChallengeKind?
        var lastToken: String?

        for round in 0..<maxRounds {
            let event: Event

            if let pending = pendingEvent {
                event = pending
                pendingEvent = nil
            } else {
                do {
                    event = try await waitForEvent(
                        timeout: round == 0 ? detectionTimeout : 10,
                        timeoutError: .timedOutWaitingForChallenge
                    )
                } catch CaptchaWebRunnerError.timedOutWaitingForChallenge {
                    if round == 0 {
                        throw CaptchaWebRunnerError.timedOutWaitingForChallenge
                    }
                    if let lastKind, let lastToken, lastKind != .imageText {
                        return CaptchaWebCompletion(
                            finalURL: lastNavigationURL ?? pageURL,
                            lastChallengeKind: lastKind,
                            fallbackToken: lastToken
                        )
                    }
                    throw CaptchaWebRunnerError.timedOutWaitingForCompletion
                }
            }

            switch event {
            case .completed(let url):
                return CaptchaWebCompletion(
                    finalURL: url,
                    lastChallengeKind: lastKind,
                    fallbackToken: nil
                )

            case .challenge(let challenge):
                lastKind = challenge.kind
                if challenge.kind == .unsupported {
                    throw CaptchaWebRunnerError.unsupportedChallenge(
                        "Amazon is showing a CAPTCHA type Flexbot can't solve automatically yet. Complete it in the Amazon app or try again."
                    )
                }

                guard let solve = self.solve else {
                    throw CaptchaWebRunnerError.pageMissing
                }
                let solution = try await solve(challenge)
                lastToken = solution.value

                let applied = await applySolution(solution, kind: challenge.kind)
                guard applied else {
                    throw CaptchaWebRunnerError.applyFailed
                }

                do {
                    let next = try await waitForEvent(
                        timeout: completionTimeout,
                        timeoutError: .timedOutWaitingForCompletion
                    )
                    switch next {
                    case .completed(let url):
                        return CaptchaWebCompletion(
                            finalURL: url,
                            lastChallengeKind: lastKind,
                            fallbackToken: lastToken
                        )
                    case .challenge(let nextChallenge):
                        pendingEvent = .challenge(nextChallenge)
                    }
                } catch CaptchaWebRunnerError.timedOutWaitingForCompletion {
                    if challenge.kind != .imageText, let lastToken {
                        return CaptchaWebCompletion(
                            finalURL: lastNavigationURL ?? pageURL,
                            lastChallengeKind: lastKind,
                            fallbackToken: lastToken
                        )
                    }
                    throw CaptchaWebRunnerError.timedOutWaitingForCompletion
                }
            }
        }

        if let completedURL {
            return CaptchaWebCompletion(
                finalURL: completedURL,
                lastChallengeKind: lastKind,
                fallbackToken: lastToken
            )
        }

        if let lastKind, let lastToken, lastKind != .imageText {
            return CaptchaWebCompletion(
                finalURL: lastNavigationURL ?? pageURL,
                lastChallengeKind: lastKind,
                fallbackToken: lastToken
            )
        }

        throw CaptchaWebRunnerError.timedOutWaitingForCompletion
    }

    // MARK: - Web view setup

    private func prepareWebView(pageURL: URL, cookieHeader: String) async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let userContentController = WKUserContentController()
        userContentController.add(self, name: CaptchaPageScript.messageHandlerName)
        userContentController.addUserScript(
            WKUserScript(
                source: CaptchaPageScript.source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        configuration.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        self.webView = webView

        for cookie in CaptchaCookieParser.cookies(fromHeader: cookieHeader) {
            await setCookie(cookie, on: webView)
        }

        attach(webView)
        webView.load(URLRequest(url: pageURL))
    }

    private func setCookie(_ cookie: HTTPCookie, on webView: WKWebView) async {
        await withCheckedContinuation { continuation in
            webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) {
                continuation.resume()
            }
        }
    }

    private func attach(_ webView: WKWebView) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return }

        let bounds = window.bounds.isEmpty ? CGRect(x: 0, y: 0, width: 390, height: 844) : window.bounds
        webView.frame = bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.insertSubview(webView, at: 0)
        hostWindow = window
    }

    private func cleanup() {
        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.configuration.userContentController.removeScriptMessageHandler(
                forName: CaptchaPageScript.messageHandlerName
            )
            webView.removeFromSuperview()
        }
        webView = nil
        hostWindow = nil
        detectedChallenge = nil
        completedURL = nil
        lastNavigationURL = nil
        lastError = nil
        lastAcceptedSignature = nil
        solve = nil
    }

    // MARK: - Waiting

    private func waitForEvent(timeout: TimeInterval, timeoutError: CaptchaWebRunnerError) async throws -> Event {
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
            if Task.isCancelled {
                throw CancellationError()
            }
            if let url = completedURL {
                completedURL = nil
                return .completed(url)
            }
            if let challenge = detectedChallenge {
                detectedChallenge = nil
                return .challenge(challenge)
            }
            if let error = lastError {
                lastError = nil
                throw error
            }
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                throw CancellationError()
            }
        }

        if let url = completedURL {
            completedURL = nil
            return .completed(url)
        }
        if let challenge = detectedChallenge {
            detectedChallenge = nil
            return .challenge(challenge)
        }
        throw timeoutError
    }

    private func applySolution(_ solution: CaptchaSolution, kind: CaptchaChallengeKind) async -> Bool {
        guard let webView else { return false }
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
}

// MARK: - WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler

extension CaptchaWebChallengeRunner: WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == CaptchaPageScript.messageHandlerName,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else {
            return
        }

        if type == "completed" {
            if let string = body["url"] as? String, let url = URL(string: string) {
                completedURL = url
            }
            return
        }

        guard type == "challenge" else { return }
        let fallbackURL = webView?.url ?? pageURL ?? URL(string: "https://www.amazon.com")!
        guard let challenge = CaptchaChallenge(message: body, fallbackPageURL: fallbackURL) else {
            return
        }

        let signature = (body["signature"] as? String)
            ?? "\(challenge.kind.rawValue)|\(challenge.pageURL.absoluteString)"
        guard signature != lastAcceptedSignature else { return }

        lastAcceptedSignature = signature
        detectedChallenge = challenge
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url,
           FlexCaptchaTokenParser.uniqueValidationId(from: url) != nil {
            completedURL = url
            decisionHandler(.cancel)
            return
        }

        if let scheme = navigationAction.request.url?.scheme?.lowercased(),
           scheme != "http", scheme != "https" {
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url {
            lastNavigationURL = url
            if FlexCaptchaTokenParser.uniqueValidationId(from: url) != nil {
                completedURL = url
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        handleNavigationError(error)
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

    private func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        lastError = .navigationFailed(FlexAPIError.friendlyMessage(for: error))
    }
}
