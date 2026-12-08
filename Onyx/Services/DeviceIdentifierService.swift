//
//  DeviceIdentifierService.swift
//  Onyx
//
//  Created on 2026/07/05.
//

import Foundation
import Security

/// Generates and retrieves a persistent device identifier stored in the
/// iOS Keychain — unlike UserDefaults, Keychain items survive app
/// deletion and reinstallation on the same physical device.
///
/// This exists specifically to close a gap in the free-tier message cap:
/// the daily limit is tied to a Firebase account, and creating a new
/// throwaway account (free, instant via disposable email) resets that
/// cap to zero. Tying a SECOND cap to the physical device means someone
/// would need an actual different device to get a fresh allowance, not
/// just a new account — a real cost/effort barrier rather than a free,
/// instant workaround.
enum DeviceIdentifierService {

    private static let service = "com.onyx.deviceid"
    private static let account = "onyx_device_identifier"

    /// Returns the persistent device ID, generating and storing one in
    /// Keychain on first call if none exists yet.
    static func getOrCreateDeviceID() -> String {
        if let existing = readFromKeychain() {
            return existing
        }

        let newID = UUID().uuidString
        saveToKeychain(newID)
        return newID
    }

    // MARK: - Keychain read/write

    private static func readFromKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let idString = String(data: data, encoding: .utf8)
        else { return nil }

        return idString
    }

    private static func saveToKeychain(_ id: String) {
        let data = Data(id.utf8)

        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        // Remove any existing entry first (shouldn't normally exist if
        // we're calling this, but defensive against edge cases).
        SecItemDelete(query as CFDictionary)

        var newItem = query
        newItem[kSecValueData as String] = data
        // .afterFirstUnlock means this survives device restarts and is
        // accessible even before the user unlocks their phone post-boot —
        // appropriate here since this is just an anonymous identifier,
        // not sensitive data.
        newItem[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        SecItemAdd(newItem as CFDictionary, nil)
    }
}
