import Darwin
import Foundation
import Security

extension Credentials {
    static func readRouterInput() throws -> Self {
        guard let host = readLine(), let address = readLine(), let username = readLine(),
              let password = readLine(), let token = readLine(), readLine() == nil else {
            throw SetupError("Expected exactly five configuration values from the router.")
        }
        let result = Self(host: host, address: address, username: username, password: password, token: token)
        try result.validate()
        return result
    }
}

struct SetupError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "local.company-vpn.openconnect",
    kSecAttrAccount as String: NSUserName()
]

func checked(_ status: OSStatus) throws {
    guard status == errSecSuccess else {
        throw SetupError("Keychain operation failed (\(status)).")
    }
}

func save(_ values: Credentials) throws {
    let data = try JSONEncoder().encode(values)
    let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if update == errSecItemNotFound {
        var attributes = query
        attributes[kSecValueData as String] = data
        try checked(SecItemAdd(attributes as CFDictionary, nil))
    } else {
        try checked(update)
    }
}

func load() throws -> Credentials {
    var request = query
    request[kSecReturnData as String] = true
    var result: CFTypeRef?
    try checked(SecItemCopyMatching(request as CFDictionary, &result))
    guard let data = result as? Data else { throw SetupError("Keychain entry is unreadable.") }
    let credentials = try JSONDecoder().decode(Credentials.self, from: data)
    try credentials.validate()
    return credentials
}

@main
struct CompanyVPNKeychainTool {
    static func main() {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            switch args.first {
            case "import" where args.count == 1:
                try save(Credentials.readRouterInput())
                print("Company VPN configuration saved in macOS Keychain.")
            case "check" where args.count == 1:
                _ = try load()
                print("Company VPN configuration is available in macOS Keychain.")
            case "prepare" where args.count == 2:
                let credentials = try load()
                let directory = URL(fileURLWithPath: args[1], isDirectory: true)
                let tokenFile = directory.appendingPathComponent("token")
            let lines = credentials.openConnectOptions(tokenFile: tokenFile.path)
                umask(0o077)
            if !credentials.token.isEmpty {
                try Data((credentials.token + "\n").utf8).write(to: tokenFile)
            }
                try Data((lines.joined(separator: "\n") + "\n").utf8)
                    .write(to: directory.appendingPathComponent("openconnect.conf"))
                print(credentials.host)
            case "password" where args.count == 1:
                print(try load().password)
            default:
                throw SetupError("Invalid Company VPN Keychain command.")
            }
        } catch {
            let message = (error as? SetupError)?.errorDescription ?? "Could not read or store the Company VPN configuration."
            fputs(message + "\n", stderr)
            exit(EXIT_FAILURE)
        }
    }
}
