import AppKit
import Combine
import Darwin
import Foundation
import Security
import SwiftUI

enum CredentialField: String, Identifiable, Sendable {
    case username
    case server
    case password
    case token

    var id: Self { self }
    var label: String {
        switch self {
        case .username: return "نام کاربری"
        case .server: return "آدرس سرور"
        case .password: return "رمز عبور"
        case .token: return "کلید OTP"
        }
    }
    var icon: String {
        switch self {
        case .username: return "person"
        case .server: return "network"
        case .password: return "lock"
        case .token: return "key.horizontal"
        }
    }
    var hint: String {
        switch self {
        case .username: return "نام کاربری جدید در اتصال بعدی استفاده می‌شه."
        case .server: return "نام میزبان یا آدرس HTTPS سرور رو وارد کن. وارد کردن IP جایگزین اختیاریه."
        case .password: return "رمز جدید در Keychain ذخیره می‌شه و در اتصال بعدی استفاده می‌شه."
        case .token: return "کلید Base32 یا لینک otpauth://totp رو وارد کن. برای حذف کلید، فیلد رو خالی ذخیره کن."
        }
    }
    var isSecret: Bool { self == .password || self == .token }

    func validated(_ value: String) throws -> String {
        if self == .token, value.trimmingCharacters(in: .whitespaces).isEmpty { return "" }
        guard Credentials.validField(value) else {
            throw AppError("مقدار جدید رو وارد کن. خط جدید و نویسه‌های کنترلی مجاز نیستن.")
        }
        guard self == .token else { return value }

        var secret = value.trimmingCharacters(in: .whitespaces)
        if let uri = URLComponents(string: secret), uri.scheme?.lowercased() == "otpauth" {
            let options = uri.queryItems ?? []
            func option(_ name: String) -> String? {
                options.first { $0.name.lowercased() == name }?.value
            }
            guard uri.host?.lowercased() == "totp",
                  option("algorithm")?.uppercased() ?? "SHA1" == "SHA1",
                  option("digits") ?? "6" == "6",
                  option("period") ?? "30" == "30",
                  let uriSecret = option("secret") else {
                throw AppError("این لینک باید TOTP شش‌رقمی با دورهٔ ۳۰ ثانیه باشد.")
            }
            secret = uriSecret
        }
        if secret.lowercased().hasPrefix("base32:") {
            secret.removeFirst("base32:".count)
        }
        let normalized = secret.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard OTPPreview(secret: normalized) != nil else {
            throw AppError("فرمت کلید معتبر نیست. خود کلید Base32 رو وارد کن.")
        }
        return "base32:" + normalized
    }
}

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct CredentialsPreview: Sendable {
    let username: String
    let host: String
    let address: String
    let password: String
    let otp: OTPPreview?
    let hasOTP: Bool

    init(_ credentials: Credentials) {
        username = credentials.username
        host = credentials.host
        address = credentials.address
        let visible = min(2, max(0, credentials.password.count - 1))
        password = String(credentials.password.prefix(visible)) + "••••"
        hasOTP = !credentials.token.isEmpty
        otp = OTPPreview(secret: credentials.token)
    }
}

enum CompanyKeychain {
    private static var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.company-vpn.openconnect",
            kSecAttrAccount as String: NSUserName()
        ]
    }

    private static func read() throws -> Credentials? {
        var request = item
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw AppError("خواندن اطلاعات ورود از Keychain انجام نشد (\(status)).")
        }
        guard let credentials = try? JSONDecoder().decode(Credentials.self, from: data) else {
            throw AppError("فرمت تنظیمات Company VPN در Keychain شناخته نشد.")
        }
        return credentials
    }

    static func preview() throws -> CredentialsPreview? {
        try read().map(CredentialsPreview.init)
    }

    private static func withLock<T>(_ operation: () throws -> T) throws -> T {
        let lock = URL(fileURLWithPath: "/tmp/company-vpn-\(getuid()).lock")
        do {
            try FileManager.default.createDirectory(
                at: lock, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw AppError("یک فرمان Company VPN در حال اجراست. بعد از پایانش دوباره تلاش کن.")
        }
        defer { try? FileManager.default.removeItem(at: lock) }
        return try operation()
    }

    static func update(_ field: CredentialField, value: String, override: String) throws -> CredentialsPreview {
        try withLock {
            guard let settings = try read() else {
                throw AppError("اول اطلاعات اتصال رو وارد کن.")
            }
            return try update(settings, field: field, value: value, override: override)
        }
    }

    private static func update(_ current: Credentials, field: CredentialField,
                               value: String, override: String) throws -> CredentialsPreview {
        var settings = current
        switch field {
        case .username:
            let name = value.trimmingCharacters(in: .whitespaces)
            guard Credentials.validField(name) else { throw AppError("نام کاربری معتبر وارد کن.") }
            settings.username = name
        case .server:
            let host = value.trimmingCharacters(in: .whitespaces)
            let address = override.trimmingCharacters(in: .whitespaces)
            guard Credentials.serverHostname(host) != nil else {
                throw AppError("نام میزبان یا آدرس HTTPS معتبر وارد کن.")
            }
            guard Credentials.validOverride(address) else {
                throw AppError("IP جایگزین باید یک IPv4 معتبر باشد یا خالی بماند.")
            }
            settings.host = host
            settings.address = address
        case .password: settings.password = try field.validated(value)
        case .token: settings.token = try field.validated(value)
        }
        try settings.validate()
        let updated = try JSONEncoder().encode(settings)
        let status = SecItemUpdate(
            item as CFDictionary, [kSecValueData as String: updated] as CFDictionary
        )
        guard status == errSecSuccess else {
            throw AppError("ذخیره در Keychain انجام نشد (\(status)).")
        }
        return CredentialsPreview(settings)
    }

    static func create(_ draft: Credentials) throws -> CredentialsPreview {
        try withLock {
            var settings = draft
            settings.host = settings.host.trimmingCharacters(in: .whitespaces)
            settings.address = settings.address.trimmingCharacters(in: .whitespaces)
            settings.username = settings.username.trimmingCharacters(in: .whitespaces)
            settings.token = try CredentialField.token.validated(settings.token)
            guard Credentials.serverHostname(settings.host) != nil else {
                throw AppError("نام میزبان یا آدرس HTTPS معتبر وارد کن.")
            }
            guard Credentials.validOverride(settings.address) else {
                throw AppError("IP جایگزین باید یک IPv4 معتبر باشد یا خالی بماند.")
            }
            guard [settings.username, settings.password].allSatisfy(Credentials.validField) else {
                throw AppError("نام کاربری و رمز عبور رو وارد کن.")
            }
            var attributes = item
            attributes[kSecValueData as String] = try JSONEncoder().encode(settings)
            let status = SecItemAdd(attributes as CFDictionary, nil)
            guard status == errSecSuccess else {
                throw AppError("ذخیره در Keychain انجام نشد (\(status)).")
            }
            return CredentialsPreview(settings)
        }
    }
}

enum VPNLink: Equatable, Sendable {
    case unknown, off, on
}

enum VPNCommand {
    enum Dependency: Equatable, Sendable {
        case ready, canInstall, noHomebrew
    }

    private static var brewPrefix: String {
        #if arch(arm64)
        "/opt/homebrew"
        #else
        "/usr/local"
        #endif
    }

    static var dependency: Dependency {
        let files = FileManager.default
        if files.isExecutableFile(atPath: "\(brewPrefix)/bin/openconnect"),
           files.isExecutableFile(atPath: "\(brewPrefix)/etc/vpnc/vpnc-script") {
            return .ready
        }
        return files.isExecutableFile(atPath: "\(brewPrefix)/bin/brew") ? .canInstall : .noHomebrew
    }

    static func installDependency() throws {
        guard dependency == .canInstall else { return }
        let brew = "\(brewPrefix)/bin/brew"
        let result = try execute(brew, arguments: ["install", "openconnect"])
        guard result.code == 0, dependency == .ready else {
            throw AppError("نصب OpenConnect انجام نشد. راهنمای نصب رو باز کن و خطای Homebrew رو بررسی کن.")
        }
    }

    static func status() -> VPNLink {
        guard let response = try? run("status") else { return .unknown }
        if response.contains("process is running") { return .on }
        if response.contains("Company VPN is off.") { return .off }
        return .unknown
    }

    @discardableResult
    static func run(_ action: String) throws -> String {
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("runtime/company-vpn").path
        let paths = [bundled, "\(brewPrefix)/bin/company-vpn"].compactMap { $0 }
        guard let path = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw AppError("فرمان company-vpn روی این مک پیدا نشد.")
        }
        let response = try execute(path, arguments: [action])
        let result = response.output
        guard response.code == 0 else {
            if result.contains("(-128)") { throw AppError("درخواست تأیید مدیر لغو شد.") }
            if result.contains("Another VPN appears active") {
                throw AppError("یک VPN دیگه فعاله. اول اون رو قطع کن.")
            }
            if result.contains("full-tunnel route check failed") {
                throw AppError("مسیریابی کل ترافیک از تونل تأیید نشد و VPN قطع شد.")
            }
            if result.contains("Authentication") || result.contains("Login failed") {
                throw AppError("ورود به VPN موفق نبود. رمز و کلید OTP رو بررسی کن.")
            }
            if result.contains("Keychain operation failed") {
                throw AppError("خواندن اطلاعات ورود از Keychain انجام نشد.")
            }
            throw AppError("عملیات VPN انجام نشد. وضعیت شبکه و اطلاعات ورود رو بررسی کن.")
        }
        return result
    }

    private static func execute(_ path: String, arguments: [String]) throws -> (code: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["COMPANY_VPN_GUI_AUTH"] = "1"
        environment["PATH"] = "\(brewPrefix)/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
        } catch {
            throw AppError("فرمان company-vpn روی این مک پیدا نشد.")
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let result = String(decoding: data, as: UTF8.self)
        return (process.terminationStatus, result)
    }
}

@MainActor
final class DashboardModel: ObservableObject {
    @Published var link: VPNLink = .unknown
    @Published var connecting = false
    @Published var editing: CredentialField?
    @Published var feedback: String?
    @Published var feedbackIsError = false
    @Published var credentials: CredentialsPreview?
    @Published var credentialError: String?
    @Published var needsSetup = false
    @Published var settingUp = false
    @Published var loadingCredentials = true
    @Published var dependency = VPNCommand.dependency
    @Published var installing = false
}

@MainActor
struct Dashboard: View {
    @StateObject private var model = DashboardModel()

    private var link: VPNLink { model.link }
    private var connecting: Bool { model.connecting }

    private var title: String {
        if connecting { return link == .on ? "در حال قطع اتصال…" : "در حال اتصال…" }
        switch link {
        case .on: return "متصل"
        case .off: return "قطع"
        case .unknown: return "وضعیت نامشخص"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            connectionPanel

            VStack(alignment: .leading, spacing: 12) {
                Text("اطلاعات ورود")
                    .font(.headline)
                if model.loadingCredentials && model.credentials == nil {
                    ProgressView("در حال خواندن Keychain…").controlSize(.small)
                } else if model.needsSetup {
                    Button("راه‌اندازی اتصال") { model.settingUp = true }
                        .buttonStyle(.borderedProminent)
                } else {
                    credentialRow(.username)
                    Divider()
                    credentialRow(.server)
                    Divider()
                    credentialRow(.password)
                    Divider()
                    credentialRow(.token)
                }
                if let credentialError = model.credentialError {
                    Text(credentialError).font(.callout).foregroundStyle(.red)
                }
            }
            .padding(16)
            .background(.quaternary.opacity(0.38), in: RoundedRectangle(cornerRadius: 14))

            if let feedback = model.feedback {
                Text(feedback)
                    .font(.callout)
                    .foregroundStyle(model.feedbackIsError ? Color.red : Color.secondary)
                    .accessibilityLabel(feedback)
                    .textSelection(.enabled)
            }
        }
        .padding(24)
        .frame(minWidth: 475, idealWidth: 520, minHeight: 455, alignment: .topLeading)
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(item: $model.editing) { field in
            CredentialEditor(field: field, credentials: model.credentials) { updated in
                model.credentials = updated
                model.credentialError = nil
                model.feedbackIsError = false
                model.feedback = "\(field.label) در Keychain ذخیره شد."
            }
            .environment(\.layoutDirection, .rightToLeft)
        }
        .sheet(isPresented: $model.settingUp) {
            SetupEditor { updated in
                model.credentials = updated
                model.needsSetup = false
                model.credentialError = nil
            }
            .environment(\.layoutDirection, .rightToLeft)
        }
        .task {
            await loadCredentials()
        }
        .task {
            while !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(for: .seconds(3)) }
                catch { break }
            }
        }
    }

    private var connectionPanel: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 46, height: 46)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Cisco Hero Client")
                        .font(.title2.weight(.semibold))
                    Text(title)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if connecting { ProgressView().controlSize(.small) }
                else {
                    Button { Task { await refresh(); await loadCredentials() } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                        .help("به‌روزرسانی وضعیت")
                        .accessibilityLabel("به‌روزرسانی وضعیت")
                }
            }
            Button(action: toggle) {
                Text(link == .on ? "قطع اتصال" : "اتصال")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(connecting || link == .unknown || (link == .off && (model.credentials == nil || model.dependency != .ready)))

            if model.dependency != .ready {
                HStack {
                    Text(model.installing ? "در حال نصب OpenConnect…" : "OpenConnect نصب نیست.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if model.dependency == .canInstall && !model.installing {
                        Button("نصب OpenConnect", action: installDependency)
                    }
                    Link("راهنمای نصب", destination: URL(string: "https://github.com/eshirdel/Cisco-Hero-client/blob/main/README.fa.md")!)
                }
                .font(.callout)
            }
        }
    }

    private func credentialRow(_ field: CredentialField) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Label(field.label, systemImage: field.icon)
                    .font(.subheadline.weight(.medium))
                credentialValue(field)
            }
            Spacer()
            Button("ویرایش \(field.label)") { model.editing = field }
                .disabled(connecting || model.credentials == nil)
        }
    }

    @ViewBuilder
    private func credentialValue(_ field: CredentialField) -> some View {
        if let credentials = model.credentials {
            switch field {
            case .username:
                valueText(credentials.username).textSelection(.enabled)
            case .server:
                valueText(credentials.host).textSelection(.enabled)
            case .password:
                valueText(credentials.password)
            case .token:
                if let otp = credentials.otp {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack(spacing: 10) {
                            valueText(otp.maskedCode(at: context.date))
                            Text("\(otp.remaining(at: context.date)) ثانیه")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(credentials.hasOTP ? "OTP unavailable" : "OTP not set")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    private func valueText(_ text: String) -> some View {
        Text(text)
            .font(.system(.callout, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .environment(\.layoutDirection, .leftToRight)
    }

    private func loadCredentials() async {
        model.loadingCredentials = true
        defer { model.loadingCredentials = false }
        do {
            let preview = try await Task.detached { try CompanyKeychain.preview() }.value
            model.credentials = preview
            model.needsSetup = preview == nil
            model.credentialError = nil
        } catch {
            model.needsSetup = false
            model.credentialError = error.localizedDescription
        }
    }

    private func refresh() async {
        guard !connecting else { return }
        model.dependency = VPNCommand.dependency
        let state = await Task.detached { VPNCommand.status() }.value
        if !connecting { model.link = state }
    }

    private func installDependency() {
        model.installing = true
        model.feedback = nil
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try VPNCommand.installDependency() }.value
                model.feedbackIsError = false
                model.feedback = "OpenConnect نصب شد."
            } catch {
                model.feedbackIsError = true
                model.feedback = error.localizedDescription
            }
            model.dependency = VPNCommand.dependency
            model.installing = false
        }
    }

    private func toggle() {
        guard !connecting, link != .unknown else { return }
        let action = link == .on ? "off" : "on"
        model.connecting = true
        model.feedback = nil
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) { try VPNCommand.run(action) }.value
                model.feedbackIsError = false
                model.feedback = action == "on" ? "مسیر اینترنت از تونل بررسی شد." : "اتصال قطع شد."
            } catch {
                model.feedbackIsError = true
                model.feedback = error.localizedDescription
            }
            model.link = await Task.detached { VPNCommand.status() }.value
            model.connecting = false
        }
    }
}

@MainActor
final class CredentialEditorModel: ObservableObject {
    @Published var value: String
    @Published var serverOverride: String
    @Published var saving = false
    @Published var failure: String?

    init(value: String, serverOverride: String) {
        self.value = value
        self.serverOverride = serverOverride
    }
}

@MainActor
struct CredentialEditor: View {
    let field: CredentialField
    let didSave: (CredentialsPreview) -> Void
    let originalHost: String
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: CredentialEditorModel
    @FocusState private var focused: Bool

    init(field: CredentialField, credentials: CredentialsPreview?, didSave: @escaping (CredentialsPreview) -> Void) {
        self.field = field
        self.didSave = didSave
        originalHost = credentials?.host ?? ""
        let prefill = field == .username ? (credentials?.username ?? "") : field == .server ? originalHost : ""
        _model = StateObject(wrappedValue: CredentialEditorModel(
            value: prefill, serverOverride: field == .server ? (credentials?.address ?? "") : ""
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("ویرایش \(field.label)").font(.title3.bold())
            Text(field.hint).foregroundStyle(.secondary)
            Group {
                if field.isSecret {
                    SecureField("\(field.label) جدید", text: $model.value)
                } else {
                    TextField(field.label, text: $model.value)
                }
            }
            .focused($focused)
            .textFieldStyle(.roundedBorder)
            .disabled(model.saving)
            .environment(\.layoutDirection, .leftToRight)
            if field == .server {
                TextField("IP جایگزین (اختیاری)", text: $model.serverOverride)
                    .textFieldStyle(.roundedBorder)
                    .disabled(model.saving)
                    .environment(\.layoutDirection, .leftToRight)
                    .onChange(of: model.value) { oldValue, newValue in
                        if Credentials.serverHostname(oldValue) == Credentials.serverHostname(originalHost),
                           Credentials.serverHostname(newValue) != Credentials.serverHostname(originalHost) {
                            model.serverOverride = ""
                        }
                    }
            }
            if let failure = model.failure {
                Text(failure).foregroundStyle(.red).font(.callout)
            }
            HStack {
                Spacer()
                Button("انصراف") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.saving)
                Button("ذخیره در Keychain", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled((model.value.isEmpty && field != .token) || model.saving)
            }
        }
        .padding(22)
        .frame(width: 425)
        .onAppear { focused = true }
        .interactiveDismissDisabled(model.saving)
    }

    private func save() {
        model.saving = true
        model.failure = nil
        let newValue = model.value
        let newOverride = model.serverOverride
        let selected = field
        Task {
            do {
                let updated = try await Task.detached(priority: .userInitiated) {
                    try CompanyKeychain.update(selected, value: newValue, override: newOverride)
                }.value
                model.value = ""
                didSave(updated)
                dismiss()
            } catch {
                model.failure = error.localizedDescription
                model.saving = false
            }
        }
    }
}

@MainActor
final class SetupModel: ObservableObject {
    @Published var draft = Credentials(host: "", address: "", username: "", password: "", token: "")
    @Published var saving = false
    @Published var failure: String?
}

@MainActor
struct SetupEditor: View {
    let didSave: (CredentialsPreview) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = SetupModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("راه‌اندازی اتصال").font(.title3.bold())
            VStack(spacing: 10) {
                TextField("آدرس سرور", text: $model.draft.host)
                TextField("IP جایگزین (اختیاری)", text: $model.draft.address)
                TextField("نام کاربری", text: $model.draft.username)
                SecureField("رمز عبور", text: $model.draft.password)
                SecureField("OTP secret (optional)", text: $model.draft.token)
            }
            .textFieldStyle(.roundedBorder)
            .environment(\.layoutDirection, .leftToRight)
            .disabled(model.saving)
            if let failure = model.failure {
                Text(failure).foregroundStyle(.red).font(.callout)
            }
            HStack {
                Spacer()
                Button("انصراف") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.saving)
                Button("ذخیره در Keychain", action: save).keyboardShortcut(.defaultAction)
                    .disabled(model.saving || [model.draft.host, model.draft.username, model.draft.password].contains(""))
            }
        }
        .padding(22)
        .frame(width: 425)
        .interactiveDismissDisabled(model.saving)
    }

    private func save() {
        model.saving = true
        model.failure = nil
        let draft = model.draft
        Task {
            do {
                let preview = try await Task.detached(priority: .userInitiated) {
                    try CompanyKeychain.create(draft)
                }.value
                model.draft.password = ""
                model.draft.token = ""
                didSave(preview)
                dismiss()
            } catch {
                model.failure = error.localizedDescription
                model.saving = false
            }
        }
    }
}

@main
struct CompanyVPNApp: App {
    var body: some Scene {
        Window("Cisco Hero Client", id: "main") {
            Dashboard()
        }
        .defaultSize(width: 520, height: 485)
        .windowResizability(.contentMinSize)
    }
}
