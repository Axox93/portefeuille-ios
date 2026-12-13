import Foundation
import Security

struct Account: Codable {
    struct Investments: Codable {
        let currentValue: Double
        let unrealizedProfitLoss: Double
    }
    let currency: String
    let totalValue: Double
    let investments: Investments
}

struct Holding: Codable, Identifiable {
    struct Instrument: Codable {
        let ticker: String
        let name: String
    }
    struct Wallet: Codable {
        let currency: String
        let currentValue: Double
        let unrealizedProfitLoss: Double
    }
    let instrument: Instrument
    let quantity: Double
    let walletImpact: Wallet
    var id: String { instrument.ticker }
}

struct Snapshot: Codable {
    let account: Account
    let positions: [Holding]
    let date: Date
    let demo: Bool
}

struct Credentials: Codable {
    let key: String
    let secret: String
    let demo: Bool

    private static let locator: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "fr.portefeuille",
        kSecAttrAccount as String: "Trading212"
    ]

    static func load() -> Self? {
        var query = locator
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        let fields = [kSecValueData as String: data]
        var status = SecItemUpdate(Self.locator as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            var query = Self.locator
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw BrokerError.message("Échec de l’enregistrement dans le trousseau.") }
    }

    static func remove() throws {
        let status = SecItemDelete(locator as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw BrokerError.message("Échec de la suppression dans le trousseau.")
        }
    }
}

enum BrokerError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

enum Trading212 {
    static func sync(_ credentials: Credentials) async throws -> Snapshot {
        async let summary: Account = get("account/summary", credentials)
        async let positions: [Holding] = get("positions", credentials)
        let (account, holdings) = try await (summary, positions)
        return Snapshot(account: account, positions: holdings, date: .now, demo: credentials.demo)
    }

    private static func get<T: Decodable>(_ path: String, _ credentials: Credentials) async throws -> T {
        let host = credentials.demo ? "demo" : "live"
        guard let url = URL(string: "https://\(host).trading212.com/api/v0/equity/\(path)") else {
            throw BrokerError.message("Adresse Trading 212 invalide.")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        let token = Data("\(credentials.key):\(credentials.secret)".utf8).base64EncodedString()
        request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 401: throw BrokerError.message("Vérifiez la clé, le secret et le mode réel ou démo.")
        case 403: throw BrokerError.message("Vérifiez les droits de lecture du compte et du portefeuille, ainsi que les restrictions IP.")
        case 429: throw BrokerError.message("Limite Trading 212 atteinte. Réessayez dans quelques secondes.")
        default: throw BrokerError.message("Trading 212 est indisponible pour le moment.")
        }
    }
}
