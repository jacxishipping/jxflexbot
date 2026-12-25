//
//  DeviceRegistrationContext.swift
//  Flexbot
//
//  Builds the device context map (FRC) Amazon expects during Flex device registration.
//

import Foundation
import CommonCrypto
import Compression
import Security

enum DeviceRegistrationContext {
    static let appName = "com.amazon.rabbit"
    static let appVersion = "303338310"
    static let deviceName = "Le X522"
    static let manufacturer = "LeMobile"
    static let osVersion = "LeEco/Le2_NA/le_s2_na:6.0.1/IFXNAOP5801910272S/61:user/release-keys"
    static let deviceType = "A1MPSLFC7L5AFK"
    static let softwareVersion = "130050002"

    static func makeDeviceSerial() -> String {
        randomHex(byteCount: 16)
    }

    static func makeAndroidID() -> String {
        randomHex(byteCount: 8)
    }

    static func makeMACAddress() -> String {
        randomHex(byteCount: 32).uppercased()
    }

    private static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        if SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes) != errSecSuccess {
            return UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Generates the encrypted `frc` value sent in `user_context_map`.
    static func makeFRC(deviceId: String, ipAddress: String, timeZone: String = "00:00") -> String? {
        let context: [String: String] = [
            "ApplicationName": appName,
            "ApplicationVersion": appVersion,
            "DeviceLanguage": "en",
            "DeviceName": deviceName,
            "DeviceOSVersion": osVersion,
            "IpAddress": ipAddress,
            "ScreenHeightPixels": "1920",
            "ScreenWidthPixels": "1280",
            "TimeZone": timeZone
        ]

        guard let json = try? JSONSerialization.data(withJSONObject: context, options: [.sortedKeys]),
              let compressed = gzipCompress(json),
              let aesKey = pbkdf2(password: deviceId, salt: "AES/CBC/PKCS7Padding", keyLength: 32),
              let hmacKey = pbkdf2(password: deviceId, salt: "HmacSHA256", keyLength: 32) else {
            return nil
        }

        var ivBytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, ivBytes.count, &ivBytes) == errSecSuccess else {
            return nil
        }
        let iv = Data(ivBytes)

        guard let ciphertext = aesCBCEncrypt(data: compressed, key: aesKey, iv: iv) else {
            return nil
        }

        let mac = hmacSHA256(key: hmacKey, data: iv + ciphertext)
        var result = Data([0x00])
        result.append(mac.prefix(8))
        result.append(iv)
        result.append(ciphertext)
        return result.base64EncodedString()
    }

    // MARK: - Gzip

    private static func gzipCompress(_ data: Data) -> Data? {
        guard let deflated = rawDeflate(data), !deflated.isEmpty else { return nil }

        var output = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03])
        output.append(deflated)

        var crc = crc32(data).littleEndian
        var size = UInt32(truncatingIfNeeded: data.count).littleEndian
        withUnsafeBytes(of: &crc) { output.append(contentsOf: $0) }
        withUnsafeBytes(of: &size) { output.append(contentsOf: $0) }
        return output
    }

    private static func rawDeflate(_ data: Data) -> Data? {
        let capacity = max(1024, data.count * 2 + 64)
        var destination = [UInt8](repeating: 0, count: capacity)
        let encodedCount = data.withUnsafeBytes { source -> Int in
            guard let baseAddress = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(
                &destination,
                capacity,
                baseAddress,
                data.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard encodedCount > 0 else { return nil }
        return Data(destination.prefix(encodedCount))
    }

    private static let crcTable: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var value = UInt32(index)
            for _ in 0..<8 {
                value = (value & 1) == 1 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
            }
            return value
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    // MARK: - Crypto helpers

    private static func pbkdf2(password: String, salt: String, keyLength: Int) -> Data? {
        let passwordBytes = Array(password.utf8).map { Int8(bitPattern: $0) }
        let saltBytes = Array(salt.utf8)
        var derived = [UInt8](repeating: 0, count: keyLength)

        let status = derived.withUnsafeMutableBufferPointer { derivedBuffer in
            passwordBytes.withUnsafeBufferPointer { passwordBuffer in
                saltBytes.withUnsafeBufferPointer { saltBuffer in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBuffer.baseAddress,
                        passwordBytes.count,
                        saltBuffer.baseAddress,
                        saltBytes.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                        1000,
                        derivedBuffer.baseAddress,
                        keyLength
                    )
                }
            }
        }

        return status == kCCSuccess ? Data(derived) : nil
    }

    private static func aesCBCEncrypt(data: Data, key: Data, iv: Data) -> Data? {
        var output = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var outputLength = 0

        let status = data.withUnsafeBytes { dataBuffer in
            key.withUnsafeBytes { keyBuffer in
                iv.withUnsafeBytes { ivBuffer in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBuffer.baseAddress,
                        key.count,
                        ivBuffer.baseAddress,
                        dataBuffer.baseAddress,
                        data.count,
                        &output,
                        output.count,
                        &outputLength
                    )
                }
            }
        }

        guard status == kCCSuccess else { return nil }
        return Data(output.prefix(outputLength))
    }

    private static func hmacSHA256(key: Data, data: Data) -> Data {
        var mac = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        key.withUnsafeBytes { keyBuffer in
            data.withUnsafeBytes { dataBuffer in
                CCHmac(
                    CCHmacAlgorithm(kCCHmacAlgSHA256),
                    keyBuffer.baseAddress,
                    key.count,
                    dataBuffer.baseAddress,
                    data.count,
                    &mac
                )
            }
        }
        return Data(mac)
    }
}
