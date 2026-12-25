//
//  AmazonAuthTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

@Suite("Amazon sign-in helpers")
struct AmazonAuthTests {
    @Test func signInURLPointsAtAmazonDeviceSignIn() throws {
        let url = AmazonAuthService().signInURL()
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(
            uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )

        #expect(components.host == "www.amazon.com")
        #expect(components.path == "/ap/signin")
        #expect(query["pageId"] == "amzn_device_na")
        #expect(query["openid.oa2.scope"] == "device_auth_access")
        #expect(query["openid.return_to"] == "https://www.amazon.com/ap/maplanding")
    }

    @Test func deviceIdentifiersHaveExpectedShapes() {
        let serial = DeviceRegistrationContext.makeDeviceSerial()
        #expect(serial.count == 32)
        #expect(serial.allSatisfy { $0.isHexDigit })

        let androidID = DeviceRegistrationContext.makeAndroidID()
        #expect(androidID.count == 16)
        #expect(androidID.allSatisfy { $0.isHexDigit })

        let mac = DeviceRegistrationContext.makeMACAddress()
        #expect(mac.count == 64)
        #expect(mac == mac.uppercased())
        #expect(mac.allSatisfy { $0.isHexDigit })
    }

    @Test func deviceContextMapIsRandomisedBase64Payload() throws {
        let deviceID = "0123456789abcdef0123456789abcdef"
        let first = try #require(DeviceRegistrationContext.makeFRC(deviceId: deviceID, ipAddress: "203.0.113.10"))
        let second = try #require(DeviceRegistrationContext.makeFRC(deviceId: deviceID, ipAddress: "203.0.113.10"))

        #expect(first != second)

        let decoded = try #require(Data(base64Encoded: first))
        #expect(decoded.count > 40)
        #expect(decoded.first == 0x00)
    }

    @MainActor
    @Test func registrationTokenIsReadFromQueryOrFragment() {
        let queryURL = URL(string: "https://www.amazon.com/ap/maplanding?openid.oa2.access_token=abc123&foo=bar")!
        #expect(AmazonSignInWebView.Coordinator.registrationToken(from: queryURL) == "abc123")

        let fragmentURL = URL(string: "https://www.amazon.com/ap/maplanding#openid.oa2.access_token=fragment456")!
        #expect(AmazonSignInWebView.Coordinator.registrationToken(from: fragmentURL) == "fragment456")

        let plainURL = URL(string: "https://www.amazon.com/ap/signin")!
        #expect(AmazonSignInWebView.Coordinator.registrationToken(from: plainURL) == nil)
    }
}
