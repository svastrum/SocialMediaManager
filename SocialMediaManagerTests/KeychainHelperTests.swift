//
//  KeychainHelperTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2025-11-20.
//

import Security
import Testing
import Foundation
@testable import SocialMediaManager

// Keychain tests don't need @MainActor - they use synchronous Security API
struct KeychainHelperTests {

    @Test func testSaveAndLoad() throws {
        let testKey = "testServiceKey_saveAndLoad"
        let testData = "testDataString".data(using: .utf8)!
        // Clear any previous data
        _ = KeychainHelper.delete(key: testKey)

        // Save data
        let status = KeychainHelper.save(key: testKey, data: testData)
        #expect(status == errSecSuccess)

        // Load data
        let loadedData = KeychainHelper.load(key: testKey)
        #expect(loadedData == testData)

        // Clean up
        _ = KeychainHelper.delete(key: testKey)
    }

    @Test func testUpdate() throws {
        let testKey = "testServiceKey_update"
        let testData = "testDataString".data(using: .utf8)!
        // Save initial data
        _ = KeychainHelper.save(key: testKey, data: testData)

        // Save new data for the same key (should update)
        let newData = "updatedTestData".data(using: .utf8)!
        let status = KeychainHelper.save(key: testKey, data: newData)
        #expect(status == errSecSuccess)

        // Load data and expect the new data
        let loadedData = KeychainHelper.load(key: testKey)
        #expect(loadedData == newData)

        // Clean up
        _ = KeychainHelper.delete(key: testKey)
    }

    @Test func testDelete() throws {
        let testKey = "testServiceKey_delete"
        let testData = "testDataString".data(using: .utf8)!
        // Save data
        _ = KeychainHelper.save(key: testKey, data: testData)

        // Delete data
        let status = KeychainHelper.delete(key: testKey)
        #expect(status == errSecSuccess)

        // Try to load data, expect nil
        let loadedData = KeychainHelper.load(key: testKey)
        #expect(loadedData == nil)
    }

    @Test func testSaveSetsAccessibilityAttribute() throws {
        let testKey = "testServiceKey_accessibility"
        let testData = "testDataString".data(using: .utf8)!
        _ = KeychainHelper.delete(key: testKey)

        let status = KeychainHelper.save(key: testKey, data: testData)
        #expect(status == errSecSuccess)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: testKey,
            kSecReturnAttributes as String: true as CFBoolean,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let copyStatus = SecItemCopyMatching(query as CFDictionary, &result)
        #expect(copyStatus == errSecSuccess)
        let attributes = result as? [String: Any]
        #expect(attributes?[kSecAttrAccessible as String] as? String ==
                kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)

        _ = KeychainHelper.delete(key: testKey)
    }

    @Test func testLoadNonExistentKey() throws {
        let testKey = "testServiceKey_nonExistent"
        // Try to load non-existent key, expect nil
        let loadedData = KeychainHelper.load(key: testKey)
        #expect(loadedData == nil)
    }
}
