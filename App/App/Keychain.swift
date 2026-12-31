import Foundation
import Security

/// Holds the code shared with the Mac.
enum Keychain {
    private static func query(_ name: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.pulse", kSecAttrAccount: name] }

    static func load(_ name: String) -> Data? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query(name).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        return status == errSecSuccess ? found as? Data : nil
    }

    /// Readable while the device is locked, so a backup can run at night. Never leaves this device.
    @discardableResult static func save(_ data: Data, as name: String) -> Bool {
        let values: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query(name) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query(name).merging(values) { $1 } as CFDictionary, nil) }
        return status == errSecSuccess
    }

    static func removeAll() { SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "local.pulse"] as CFDictionary) }
    static func remove(_ name: String) { SecItemDelete(query(name) as CFDictionary) }
}
