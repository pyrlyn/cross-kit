import Foundation

/// Offline shared command surface; deliberately no installer or uninstaller.
public enum LanguageServerCommand: Equatable, Sendable {
    case list
    case status(Language?)
    case enable(Language)
    case disable(Language)
    case planInstall(Language, provider: LanguageServerProviderID?, version: String?)
    case planUninstall(Language)
}

public struct LanguageServerCommandInvocation: Equatable, Sendable {
    public let command: LanguageServerCommand
    public let json: Bool
}

public enum LanguageServerCommandError: Error, Equatable, Sendable {
    case invalidArguments
    case executionUnavailable
}

public enum LanguageServerCommandParser {
    /// Arguments after the canonical crosskit lsp prefix.
    public static func parse(_ arguments: [String]) throws -> LanguageServerCommandInvocation {
        var args = arguments
        let json = args.last == "--json"
        if json { args.removeLast() }
        guard let verb = args.first else { throw LanguageServerCommandError.invalidArguments }
        args.removeFirst()
        func language(_ raw: String?) throws -> Language {
            guard let raw, let language = Language(rawValue: raw) else { throw LanguageServerCommandError.invalidArguments }
            return language
        }
        let command: LanguageServerCommand
        switch verb {
        case "list":
            guard args.isEmpty else { throw LanguageServerCommandError.invalidArguments }
            command = .list
        case "status":
            guard args.count <= 1 else { throw LanguageServerCommandError.invalidArguments }
            command = .status(args.isEmpty ? nil : try language(args.first))
        case "enable", "disable":
            guard args.count == 1 else { throw LanguageServerCommandError.invalidArguments }
            let value = try language(args.first)
            command = verb == "enable" ? .enable(value) : .disable(value)
        case "install":
            let value = try language(args.first)
            args.removeFirst()
            var provider: LanguageServerProviderID?
            var version: String?
            var dryRun = false
            while let option = args.first {
                args.removeFirst()
                switch option {
                case "--dry-run":
                    guard !dryRun else { throw LanguageServerCommandError.invalidArguments }
                    dryRun = true
                case "--provider":
                    guard provider == nil, let raw = args.first,
                          let id = LanguageServerProviderID(rawValue: raw) else { throw LanguageServerCommandError.invalidArguments }
                    args.removeFirst(); provider = id
                case "--version":
                    guard version == nil, let raw = args.first,
                          raw.range(of: #"^v?[0-9][0-9A-Za-z._+-]*$"#, options: .regularExpression) != nil,
                          !raw.contains("..") else { throw LanguageServerCommandError.invalidArguments }
                    args.removeFirst(); version = raw
                default: throw LanguageServerCommandError.invalidArguments
                }
            }
            guard dryRun else { throw LanguageServerCommandError.executionUnavailable }
            command = .planInstall(value, provider: provider, version: version)
        case "uninstall":
            guard args.count == 2, args.last == "--dry-run" else { throw LanguageServerCommandError.executionUnavailable }
            command = .planUninstall(try language(args.first))
        default: throw LanguageServerCommandError.invalidArguments
        }
        return .init(command: command, json: json)
    }
}

public struct LanguageServerCommandResult: Equatable, Codable, Sendable {
    public enum Outcome: String, Codable, Sendable { case success, blocked }
    public let outcome: Outcome
    public let inventory: [LanguageServerInventory]
    public let plan: LanguageServerInstallPlan?
    public let reason: String?
}

/// Future CLI and host adapters share this service and management actor.
/// Disabling writes the shared preference; the live host must stop clients.
public struct LanguageServerCommandService: Sendable {
    public let manager: LanguageServerManagement
    public init(manager: LanguageServerManagement) { self.manager = manager }

    public func execute(_ command: LanguageServerCommand) async -> LanguageServerCommandResult {
        switch command {
        case .list, .status(nil):
            return .init(outcome: .success, inventory: await manager.list(), plan: nil, reason: nil)
        case .status(let language?):
            return .init(outcome: .success, inventory: [await manager.status(language)], plan: nil, reason: nil)
        case .enable(let language), .disable(let language):
            let enabled: Bool
            if case .enable = command { enabled = true } else { enabled = false }
            return .init(outcome: .success, inventory: [await manager.setEnabled(enabled, for: language)], plan: nil, reason: nil)
        case .planInstall(let language, let provider, let version):
            do {
                let plan = try await manager.planInstall(language, provider: provider, version: version)
                return .init(outcome: .success, inventory: [await manager.status(language)], plan: plan, reason: nil)
            } catch {
                return .init(outcome: .blocked, inventory: [await manager.status(language)], plan: nil, reason: Self.reason(error))
            }
        case .planUninstall(let language):
            return .init(outcome: .blocked, inventory: [await manager.status(language)], plan: nil,
                         reason: "managedReceiptRequired")
        }
    }

    private static func reason(_ error: Error) -> String {
        guard let error = error as? LanguageServerPlanError else { return "unavailable" }
        switch error {
        case .disabled: return "disabled"
        case .invalidCustomPath: return "invalidCustomPath"
        case .existingServer: return "existingServer"
        case .unsupportedProvider: return "unsupportedProvider"
        case .noReviewedRelease: return "noReviewedRelease"
        case .ambiguousRelease: return "ambiguousRelease"
        case .unmetPrerequisite(let key, let state): return "prerequisite:\(key.rawValue):\(state.rawValue)"
        }
    }
}
