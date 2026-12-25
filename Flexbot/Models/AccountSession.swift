//
//  AccountSession.swift
//  Flexbot
//

import Foundation

/// Tokens and device identity for the signed-in Amazon Flex account.
/// Stored in Keychain, never in UserDefaults.
struct AccountSession: Codable, Equatable {
    let refreshToken: String
    var accessToken: String
    let cookieHeader: String
    let instanceId: String
    let connectedAt: Date
}

/// Raw result handed over by the in-app Amazon sign-in sheet.
struct AmazonSignInResult: Equatable {
    let registrationToken: String
    let cookieHeader: String
}
