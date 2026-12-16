// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import Foundation
import Security

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Native iOS Security.framework Keychain store persisting Ninebot BLE credentials (SN + BLE key)
/// and custom vehicle profile securely on-device (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
final class KeychainCredentialStore: NinebotCredentialStoreProtocol {
    private let service = "com.zyfzsi.ninebotdash.ble"
    private let credentialsAccount = "ble_v2_credentials"
    private let pairedCredentialsAccount = "ble_paired_credentials"
    private let profileAccount = "vehicle_profile"
    private let amapKeyAccount = "amap_web_service_key"

    func loadCredentials() throws -> NinebotBLECredentials? {
        guard let data = try readItem(account: credentialsAccount) else { return nil }
        return try JSONDecoder().decode(NinebotBLECredentials.self, from: data)
    }

    func saveCredentials(_ credentials: NinebotBLECredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        try writeItem(data: data, account: credentialsAccount)
    }

    func deleteCredentials() throws {
        try deleteItem(account: credentialsAccount)
    }

    func loadPairedCredentials() throws -> NinebotBLECredentials? {
        guard let data = try readItem(account: pairedCredentialsAccount) else { return nil }
        return try JSONDecoder().decode(NinebotBLECredentials.self, from: data)
    }

    func savePairedCredentials(_ credentials: NinebotBLECredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        try writeItem(data: data, account: pairedCredentialsAccount)
    }

    func deletePairedCredentials() throws {
        try deleteItem(account: pairedCredentialsAccount)
    }

    func loadProfile() throws -> NinebotVehicleProfile? {
        guard let data = try readItem(account: profileAccount) else { return nil }
        return try JSONDecoder().decode(NinebotVehicleProfile.self, from: data)
    }

    func saveProfile(_ profile: NinebotVehicleProfile) throws {
        let data = try JSONEncoder().encode(profile)
        try writeItem(data: data, account: profileAccount)
    }

    func loadAmapKey() throws -> String? {
        guard let data = try readItem(account: amapKeyAccount),
              let raw = String(data: data, encoding: .utf8) else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    func saveAmapKey(_ key: String) throws {
        let cleaned = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let data = cleaned.data(using: .utf8) else {
            try deleteAmapKey()
            return
        }
        try writeItem(data: data, account: amapKeyAccount)
    }

    func deleteAmapKey() throws {
        try deleteItem(account: amapKeyAccount)
    }

    // MARK: - Keychain Primitives

    private func readItem(account: String) throws -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: "Keychain 读取失败 (\(status))"
            ])
        }
        return result as? Data
    }

    private func writeItem(data: Data, account: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData] = data
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(addStatus), userInfo: [
                    NSLocalizedDescriptionKey: "Keychain 写入失败 (\(addStatus))"
                ])
            }
            return
        }
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(updateStatus), userInfo: [
            NSLocalizedDescriptionKey: "Keychain 更新失败 (\(updateStatus))"
        ])
    }

    private func deleteItem(account: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: "Keychain 删除失败 (\(status))"
            ])
        }
    }
}
#endif
