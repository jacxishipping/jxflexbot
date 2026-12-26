//
//  CaptchaSolverTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

@Suite("CAPTCHA solver client")
struct CaptchaSolverTests {
    private let pageURL = URL(string: "https://www.amazon.com/aaut/verify/flex-offers/challenge?challengeType=ARKOSE_LEVEL_2")!

    @Test func baseURLNormalisationAcceptsServiceVariants() {
        #expect(CaptchaSolverClient.normalizedBaseURLString("https://api.2captcha.com") == "https://api.2captcha.com")
        #expect(CaptchaSolverClient.normalizedBaseURLString("  https://api.2captcha.com/ ") == "https://api.2captcha.com")
        #expect(CaptchaSolverClient.normalizedBaseURLString("https://api.2captcha.com/createTask") == "https://api.2captcha.com")
        #expect(CaptchaSolverClient.normalizedBaseURLString("https://api.2captcha.com/getTaskResult") == "https://api.2captcha.com")
        #expect(CaptchaSolverClient.normalizedBaseURLString("https://solver.example.com/proxy") == "https://solver.example.com/proxy")

        #expect(CaptchaSolverClient.normalizedBaseURLString("http://api.2captcha.com") == nil)
        #expect(CaptchaSolverClient.normalizedBaseURLString("api.2captcha.com") == nil)
        #expect(CaptchaSolverClient.normalizedBaseURLString("") == nil)
    }

    @Test func imageChallengeBuildsImageToTextTask() throws {
        let challenge = CaptchaChallenge(
            kind: .imageText,
            pageURL: URL(string: "https://www.amazon.com/ap/signin")!,
            imageURLString: "https://captcha.example/image.png",
            imageBase64: "aGVsbG8="
        )

        let body = try CaptchaSolverClient.createTaskBody(for: challenge, apiKey: "test-key")
        let task = try #require(body["task"] as? [String: Any])

        #expect(body["clientKey"] as? String == "test-key")
        #expect(task["type"] as? String == "ImageToTextTask")
        #expect(task["body"] as? String == "aGVsbG8=")
        #expect(task["numeric"] as? Int == 0)
        #expect(task["case"] as? Bool == true)
    }

    @Test func imageChallengeWithoutImageDataThrows() {
        let challenge = CaptchaChallenge(
            kind: .imageText,
            pageURL: pageURL,
            imageURLString: "https://captcha.example/image.png"
        )

        #expect(throws: CaptchaSolverError.imageUnavailable) {
            _ = try CaptchaSolverClient.createTaskBody(for: challenge, apiKey: "test-key")
        }
    }

    @Test func captchaImageURLPolicyAllowsOnlyHTTPSAmazonHosts() {
        #expect(CaptchaImageLoader.isAllowedAmazonURL(URL(string: "https://www.amazon.com/captcha.png")!))
        #expect(CaptchaImageLoader.isAllowedAmazonURL(URL(string: "https://images-na.ssl-images-amazon.com/captcha.png")!))
        #expect(!CaptchaImageLoader.isAllowedAmazonURL(URL(string: "http://www.amazon.com/captcha.png")!))
        #expect(!CaptchaImageLoader.isAllowedAmazonURL(URL(string: "https://evilamazon.com/captcha.png")!))
        #expect(!CaptchaImageLoader.isAllowedAmazonURL(URL(string: "https://amazon.com.evil.test/captcha.png")!))
    }

    @Test func arkoseChallengeBuildsFunCaptchaTaskWithSiteKeyAndBlob() throws {
        let challenge = CaptchaChallenge(
            kind: .arkose,
            pageURL: pageURL,
            siteKey: "2F1CD804-FE45-F12B-9723-240962EBA6F8",
            subdomain: "client-api.arkoselabs.com",
            dataBlob: "blob-value-123"
        )

        let body = try CaptchaSolverClient.createTaskBody(for: challenge, apiKey: "test-key")
        let task = try #require(body["task"] as? [String: Any])

        #expect(task["type"] as? String == "FunCaptchaTaskProxyless")
        #expect(task["websiteURL"] as? String == pageURL.absoluteString)
        #expect(task["websitePublicKey"] as? String == "2F1CD804-FE45-F12B-9723-240962EBA6F8")
        #expect(task["funcaptchaApiJSSubdomain"] as? String == "client-api.arkoselabs.com")

        let dataString = try #require(task["data"] as? String)
        let dataObject = try #require(
            JSONSerialization.jsonObject(with: Data(dataString.utf8)) as? [String: Any]
        )
        #expect(dataObject["blob"] as? String == "blob-value-123")
    }

    @Test func arkoseChallengeWithoutSiteKeyThrows() {
        let challenge = CaptchaChallenge(kind: .arkose, pageURL: pageURL, dataBlob: "blob")

        #expect(throws: CaptchaSolverError.unsupportedChallenge) {
            _ = try CaptchaSolverClient.createTaskBody(for: challenge, apiKey: "test-key")
        }
    }

    @Test func recaptchaChallengeBuildsRecaptchaTask() throws {
        let challenge = CaptchaChallenge(
            kind: .recaptchaV2,
            pageURL: pageURL,
            siteKey: "site-key-123"
        )

        let body = try CaptchaSolverClient.createTaskBody(for: challenge, apiKey: "test-key")
        let task = try #require(body["task"] as? [String: Any])

        #expect(task["type"] as? String == "RecaptchaV2TaskProxyless")
        #expect(task["websiteURL"] as? String == pageURL.absoluteString)
        #expect(task["websiteKey"] as? String == "site-key-123")
    }

    @Test func unsupportedChallengeThrows() {
        let challenge = CaptchaChallenge(kind: .unsupported, pageURL: pageURL)

        #expect(throws: CaptchaSolverError.unsupportedChallenge) {
            _ = try CaptchaSolverClient.createTaskBody(for: challenge, apiKey: "test-key")
        }
    }

    @Test func createTaskResponseCanReturnTaskIDOrImmediateSolution() throws {
        let taskJSON = Data(#"{"errorId":0,"taskId":"task-1"}"#.utf8)
        #expect(try CaptchaSolverClient.parseCreateTaskResponse(taskJSON) == .task("task-1"))

        let readyJSON = Data(#"{"errorId":0,"status":"ready","solution":{"text":"ab12"}}"#.utf8)
        #expect(try CaptchaSolverClient.parseCreateTaskResponse(readyJSON) == .solution(.text("ab12")))
    }

    @Test func taskResultParsingHandlesProcessingAndSolutions() throws {
        let processing = Data(#"{"errorId":0,"status":"processing"}"#.utf8)
        #expect(try CaptchaSolverClient.parseTaskResultResponse(processing) == nil)

        let token = Data(#"{"errorId":0,"status":"ready","solution":{"token":"solved-token"}}"#.utf8)
        #expect(try CaptchaSolverClient.parseTaskResultResponse(token) == .token("solved-token"))

        let recaptcha = Data(#"{"errorId":0,"status":"ready","solution":{"gRecaptchaResponse":"recaptcha-token"}}"#.utf8)
        #expect(try CaptchaSolverClient.parseTaskResultResponse(recaptcha) == .token("recaptcha-token"))

        let text = Data(#"{"errorId":0,"status":"ready","solution":{"text":"  hello  "}}"#.utf8)
        #expect(try CaptchaSolverClient.parseTaskResultResponse(text) == .text("hello"))
    }

    @Test func providerErrorsBecomeReadableMessages() throws {
        let response = Data(#"{"errorId":1,"errorCode":"ERROR_ZERO_BALANCE","errorDescription":"no funds"}"#.utf8)

        do {
            _ = try CaptchaSolverClient.parseTaskResultResponse(response)
            Issue.record("Expected a provider error")
        } catch let error as CaptchaSolverError {
            #expect(error == .provider("Your CAPTCHA solver account has no balance."))
        }

        #expect(CaptchaSolverClient.message(forProviderCode: "ERROR_KEY_DOES_NOT_EXIST").contains("rejected"))
        #expect(CaptchaSolverClient.message(forProviderCode: "ERROR_CAPTCHA_UNSOLVABLE").contains("couldn't solve"))
        #expect(CaptchaSolverClient.message(forProviderCode: "SOME_NEW_CODE", description: "Try later").contains("SOME_NEW_CODE"))
    }
}

@Suite("CAPTCHA challenge parsing")
struct CaptchaChallengeParsingTests {
    @Test func detectorMessageBuildsChallenge() throws {
        let fallback = URL(string: "https://www.amazon.com/ap/signin")!
        let message: [String: Any] = [
            "kind": "arkose",
            "pageURL": "https://www.amazon.com/aaut/verify/flex-offers/challenge",
            "siteKey": "2F1CD804-FE45-F12B-9723-240962EBA6F8",
            "subdomain": "client-api.arkoselabs.com",
            "dataBlob": "blob",
            "signature": "arkose|sig"
        ]

        let challenge = try #require(CaptchaChallenge(message: message, fallbackPageURL: fallback))
        #expect(challenge.kind == .arkose)
        #expect(challenge.pageURL.absoluteString == "https://www.amazon.com/aaut/verify/flex-offers/challenge")
        #expect(challenge.siteKey == "2F1CD804-FE45-F12B-9723-240962EBA6F8")
        #expect(challenge.subdomain == "client-api.arkoselabs.com")
        #expect(challenge.dataBlob == "blob")
        #expect(challenge.imageBase64 == nil)
    }

    @Test func imageDetectorMessageUsesImageURL() throws {
        let fallback = URL(string: "https://www.amazon.com/ap/signin")!
        let message: [String: Any] = [
            "kind": "imageText",
            "imageURL": "https://captcha.example/image.png"
        ]

        let challenge = try #require(CaptchaChallenge(message: message, fallbackPageURL: fallback))
        #expect(challenge.kind == .imageText)
        #expect(challenge.pageURL == fallback)
        #expect(challenge.imageURLString == "https://captcha.example/image.png")
    }

    @Test func unknownOrMissingKindIsRejected() {
        let fallback = URL(string: "https://www.amazon.com")!
        #expect(CaptchaChallenge(message: ["kind": "unknown"], fallbackPageURL: fallback) == nil)
        #expect(CaptchaChallenge(message: [:], fallbackPageURL: fallback) == nil)
    }

    @Test func uniqueValidationIDIsReadFromSessionTokenJSON() {
        let json = #"{"uniqueValidationId":"validation-123","other":"value"}"#
        let encoded = json.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? json
        let url = URL(string: "https://www.amazon.com/?clientId=flex-offers&sessionToken=\(encoded)")!

        #expect(FlexCaptchaTokenParser.uniqueValidationId(from: url) == "validation-123")
        #expect(FlexCaptchaTokenParser.uniqueValidationId(fromSessionToken: json) == "validation-123")
    }

    @Test func nonJSONSessionTokenFallsBackToRawValue() {
        let url = URL(string: "https://www.amazon.com/?sessionToken=raw-token-456")!
        #expect(FlexCaptchaTokenParser.uniqueValidationId(from: url) == "raw-token-456")
        #expect(FlexCaptchaTokenParser.uniqueValidationId(fromSessionToken: "raw-token-456") == "raw-token-456")
    }

    @Test func missingOrEmptySessionTokenReturnsNil() {
        let url = URL(string: "https://www.amazon.com/ap/signin")!
        #expect(FlexCaptchaTokenParser.uniqueValidationId(from: url) == nil)
        #expect(FlexCaptchaTokenParser.uniqueValidationId(fromSessionToken: "   ") == nil)
    }

    @Test func cookieHeaderBecomesAmazonCookies() {
        let cookies = CaptchaCookieParser.cookies(
            fromHeader: "session-id=abc; session-token=tok=en; quoted=\"value\"; __Secure-test=secure"
        )

        #expect(cookies.count == 4)
        #expect(cookies.contains { $0.name == "session-id" && $0.value == "abc" && $0.domain == ".amazon.com" })
        #expect(cookies.contains { $0.name == "session-token" && $0.value == "tok=en" })
        #expect(cookies.contains { $0.name == "quoted" && $0.value == "value" })
        #expect(cookies.contains { $0.name == "__Secure-test" && $0.isSecure })
    }

    @Test func phaseDescribesItsState() {
        let now = Date()
        let detecting = CaptchaPhase.detecting(origin: .offerRefresh, startedAt: now)
        #expect(detecting.isBusy)
        #expect(!detecting.isPaused)
        #expect(detecting.origin == .offerRefresh)
        #expect(detecting.title == "Checking verification")

        let solving = CaptchaPhase.solving(kind: .arkose, origin: .offerRefresh, startedAt: now)
        #expect(solving.isBusy)
        #expect(solving.title.contains("Solving"))

        let solved = CaptchaPhase.succeeded(kind: .arkose, origin: .offerRefresh, at: now, duration: 4.2)
        #expect(!solved.isBusy)
        #expect(solved.detail.contains("4.2s"))
        #expect(solved.origin == .offerRefresh)

        let paused = CaptchaPhase.paused(message: "Solver failed", origin: .signIn, at: now)
        #expect(paused.isPaused)
        #expect(paused.title == "Needs attention")
        #expect(paused.detail == "Solver failed")
    }
}
