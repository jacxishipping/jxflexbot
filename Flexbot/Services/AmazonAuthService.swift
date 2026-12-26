//
//  AmazonAuthService.swift
//  Flexbot
//
//  Completes Amazon's device sign-in and keeps the Flex access token fresh.
//

import Foundation

enum AmazonAuthError: LocalizedError, Equatable {
    case invalidResponse
    case registrationFailed(String)
    case network(String)
    case sessionExpired
    case persistenceFailed

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Amazon sent an unexpected response. Try connecting again."
        case .registrationFailed(let message), .network(let message):
            message
        case .sessionExpired:
            "Your Amazon session expired. Reconnect your account in Settings."
        case .persistenceFailed:
            "Flexbot couldn't securely save your Amazon session. Check device storage and try again."
        }
    }
}

struct AmazonAuthService {
    private static let tokenURL = URL(string: "https://api.amazon.com/auth/token")!
    private static let registerURL = URL(string: "https://api.amazon.com/auth/register")!

    /// The device sign-in page. The user signs in on Amazon directly; Flexbot only receives the one-time registration token.
    func signInURL() -> URL {
        let string = "https://www.amazon.com/ap/signin?ie=UTF8&clientContext=134-9172090-0857541&openid.pape.max_auth_age=0&use_global_authentication=false&accountStatusPolicy=P1&openid.identity=http%3A%2F%2Fspecs.openid.net%2Fauth%2F2.0%2Fidentifier_select&use_audio_captcha=false&language=en_US&pageId=amzn_device_na&arb=97b4a0fe-13b8-45fd-b405-ae94b0fec45b&openid.return_to=https%3A%2F%2Fwww.amazon.com%2Fap%2Fmaplanding&openid.assoc_handle=amzn_device_na&openid.oa2.response_type=token&openid.mode=checkid_setup&openid.ns.pape=http%3A%2F%2Fspecs.openid.net%2Fextensions%2Fpape%2F1.0&openid.ns.oa2=http%3A%2F%2Fwww.amazon.com%2Fap%2Fext%2Foauth%2F2&openid.oa2.scope=device_auth_access&openid.claimed_id=http%3A%2F%2Fspecs.openid.net%2Fauth%2F2.0%2Fidentifier_select&disableLoginPrepopulate=0&openid.oa2.client_id=device%3A32663430323338643639356262653236326265346136356131376439616135392341314d50534c4643374c3541464b&openid.ns=http%3A%2F%2Fspecs.openid.net%2Fauth%2F2.0"
        return URL(string: string)!
    }

    func completeSignIn(registrationToken: String, cookieHeader: String) async throws -> AccountSession {
        let deviceId = DeviceRegistrationContext.makeDeviceSerial()
        let ipAddress = await fetchPublicIP()
        let frc = DeviceRegistrationContext.makeFRC(deviceId: deviceId, ipAddress: ipAddress) ?? ""

        let payload: [String: Any] = [
            "auth_data": [
                "access_token": registrationToken
            ],
            "cookies": [
                "domain": ".amazon.com",
                "website_cookies": []
            ],
            "device_metadata": [
                "android_id": DeviceRegistrationContext.makeAndroidID(),
                "device_os_family": "android",
                "device_serial": deviceId,
                "device_type": DeviceRegistrationContext.deviceType,
                "mac_address": DeviceRegistrationContext.makeMACAddress(),
                "manufacturer": DeviceRegistrationContext.manufacturer,
                "model": DeviceRegistrationContext.deviceName,
                "os_version": "30",
                "product": DeviceRegistrationContext.deviceName
            ],
            "registration_data": [
                "app_name": DeviceRegistrationContext.appName,
                "app_version": DeviceRegistrationContext.appVersion,
                "device_model": DeviceRegistrationContext.deviceName,
                "device_serial": deviceId,
                "device_type": DeviceRegistrationContext.deviceType,
                "domain": "Device",
                "os_version": DeviceRegistrationContext.osVersion,
                "software_version": DeviceRegistrationContext.softwareVersion
            ],
            "requested_extensions": ["device_info", "customer_info"],
            "requested_token_type": ["bearer", "mac_dms", "store_authentication_cookie", "website_cookies"],
            "user_context_map": ["frc": frc]
        ]

        var request = URLRequest(url: Self.registerURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("utf-8", forHTTPHeaderField: "Accept-Charset")
        request.setValue("api.amazon.com", forHTTPHeaderField: "x-amzn-identity-auth-domain")
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AmazonAuthError.network(FlexAPIError.friendlyMessage(for: error))
        }

        guard let http = response as? HTTPURLResponse else {
            throw AmazonAuthError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw AmazonAuthError.registrationFailed(Self.amazonErrorMessage(from: data) ?? "Amazon sign-in failed (HTTP \(http.statusCode)).")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AmazonAuthError.invalidResponse
        }

        guard let responseObject = json["response"] as? [String: Any],
              let success = responseObject["success"] as? [String: Any],
              let tokens = success["tokens"] as? [String: Any],
              let bearer = tokens["bearer"] as? [String: Any],
              let accessToken = bearer["access_token"] as? String,
              let refreshToken = bearer["refresh_token"] as? String else {
            let message = Self.amazonErrorMessage(from: data)
                ?? "Amazon couldn't finish connecting this device. Try signing in again."
            throw AmazonAuthError.registrationFailed(message)
        }

        return AccountSession(
            refreshToken: refreshToken,
            accessToken: accessToken,
            cookieHeader: cookieHeader,
            instanceId: UUID().uuidString,
            connectedAt: Date()
        )
    }

    func refresh(_ session: AccountSession) async throws -> AccountSession {
        let payload: [String: String] = [
            "app_name": DeviceRegistrationContext.appName,
            "app_version": DeviceRegistrationContext.appVersion,
            "source_token_type": "refresh_token",
            "source_token": session.refreshToken,
            "requested_token_type": "access_token"
        ]

        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("api.amazon.com", forHTTPHeaderField: "x-amzn-identity-auth-domain")
        request.setValue("Dalvik/2.1.0 (Linux; U; Android 10; Pixel 2 Build/OPM1.171019.021)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AmazonAuthError.network(FlexAPIError.friendlyMessage(for: error))
        }

        guard let http = response as? HTTPURLResponse else {
            throw AmazonAuthError.invalidResponse
        }

        guard (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            if (400...499).contains(http.statusCode) {
                throw AmazonAuthError.sessionExpired
            }
            throw AmazonAuthError.invalidResponse
        }

        var updated = session
        updated.accessToken = accessToken
        return updated
    }

    private func fetchPublicIP() async -> String {
        var request = URLRequest(url: URL(string: "https://api.ipify.org")!)
        request.timeoutInterval = 4
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let ip = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !ip.isEmpty,
                  ip.count <= 64,
                  ip.range(of: #"^[0-9a-fA-F:.]+$"#, options: .regularExpression) != nil else {
                return "127.0.0.1"
            }
            return ip
        } catch {
            return "127.0.0.1"
        }
    }

    private static func amazonErrorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let response = json["response"] as? [String: Any] {
            if response["challenge"] != nil {
                return "Amazon needs another verification step. Try signing in again and complete every prompt."
            }
            if let failure = response["failure"] as? [String: Any] {
                if let message = failure["message"] as? String, !message.isEmpty {
                    return message
                }
                if let code = failure["code"] as? String, !code.isEmpty {
                    return "Amazon couldn't connect this device (\(code))."
                }
            }
        }

        if let message = json["message"] as? String, !message.isEmpty {
            return message
        }
        if let error = json["error_description"] as? String, !error.isEmpty {
            return error
        }
        return nil
    }
}
