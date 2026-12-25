import Foundation
import Security

struct Credentials {
    let user: String
    let password: String
}

/// 账号密码保存在本机钥匙串（仅本机、首次解锁后可读）。
enum CredentialStore {

    private static let service = "com.zuo.shiguang.basic"
    private static let account = "web"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func load() -> Credentials? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let user = obj["u"], let password = obj["p"] else { return nil }
        return Credentials(user: user, password: password)
    }

    static func save(_ creds: Credentials) {
        clear()
        let payload = (try? JSONSerialization.data(withJSONObject: ["u": creds.user, "p": creds.password])) ?? Data()
        var query = baseQuery
        query[kSecValueData as String] = payload
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

/// 服务器地址配置：默认阿里云入口，可在登录页修改（同时也能填绿联云内网地址）。
enum ServerConfig {

    static let defaultURLString = "http://60.205.178.145:8765/"
    private static let key = "shiguang.server.url"

    static var urlString: String {
        get { UserDefaults.standard.string(forKey: key) ?? defaultURLString }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func normalizedURL(from raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var comps = URLComponents(string: text),
              let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = comps.host, !host.isEmpty else { return nil }
        if comps.path.isEmpty { comps.path = "/" }
        return comps.url
    }

    static func currentURL() -> URL? {
        normalizedURL(from: urlString)
    }
}
