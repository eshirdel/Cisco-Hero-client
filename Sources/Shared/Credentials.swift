import Darwin
import Foundation

struct Credentials: Codable, Sendable {
    var host: String
    var address: String
    var username: String
    var password: String
    var token: String

    static func serverHostname(_ server: String) -> String? {
        guard !server.isEmpty,
              !server.unicodeScalars.contains(where: {
                  CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
              }) else { return nil }
        let url = server.contains("://") ? server : "https://" + server
        guard let parts = URLComponents(string: url),
              parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              let name = parts.host,
              name.range(of: #"^[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?$"#, options: .regularExpression) != nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        return name
    }

    static func validOverride(_ address: String) -> Bool {
        guard !address.isEmpty else { return true }
        var ipv4 = in_addr()
        return address.withCString { inet_pton(AF_INET, $0, &ipv4) } == 1
    }

    static func validField(_ value: String) -> Bool {
        !value.isEmpty && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    func validate() throws {
        guard Self.serverHostname(host) != nil,
              Self.validOverride(address),
              [username, password].allSatisfy(Self.validField),
              token.isEmpty || Self.validField(token) else {
            throw CredentialValidationError()
        }
    }

    func openConnectOptions(tokenFile: String) -> [String] {
        var options = ["user=\(username)"]
        if !address.isEmpty, let server = Self.serverHostname(host) {
            options.append("resolve=\(server):\(address)")
        }
        if !token.isEmpty {
            options.append("token-mode=totp")
            options.append("token-secret=@\(tokenFile)")
        }
        return options
    }
}

struct CredentialValidationError: LocalizedError {
    var errorDescription: String? { "Incomplete or invalid Company VPN configuration." }
}
