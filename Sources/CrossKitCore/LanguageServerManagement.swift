import Foundation

/// Installation families are separate from languages: JavaScript and TypeScript share
/// packages, while native TypeScript and its legacy server are different providers.
public enum LanguageServerProviderID: String, CaseIterable, Codable, Sendable {
    case kotlin, zls, rustAnalyzer = "rust-analyzer", clangd
    case typescript = "typescript-language-server", nativeTypeScript = "typescript-native", wat = "wat_server"
}

public enum ServerPrerequisite: String, CaseIterable, Codable, Sendable {
    case java, zig, rustToolchain, rustSources, node, typescript
}

/// Inspection is intentionally metadata-only; an executable being present does not prove
/// runtime or version compatibility. Unknown prerequisites are not silently approved.
public enum PrerequisiteAvailability: String, Codable, Sendable {
    case present, missing, incompatible, unknown
}

public struct LanguageServerProvider: Equatable, Sendable {
    public let id: LanguageServerProviderID
    public let languages: [Language]
    public let executableNames: [String]
    public let upstream: URL
    public let prerequisites: [ServerPrerequisite]

    public init(id: LanguageServerProviderID, languages: [Language], executableNames: [String],
                upstream: URL, prerequisites: [ServerPrerequisite] = []) {
        self.id = id
        self.languages = languages
        self.executableNames = executableNames
        self.upstream = upstream
        self.prerequisites = prerequisites
    }
}

public enum ServerArchitecture: String, Codable, Sendable {
    case arm64, x86_64

    public static var current: Self {
        #if arch(arm64)
        return .arm64
        #else
        return .x86_64
        #endif
    }
}

/// A reviewed **exact** artifact pin. The built-in catalog intentionally has no
/// download pins until the release assets, architecture and checksums are audited.
public struct LanguageServerRelease: Equatable, Codable, Sendable {
    public let provider: LanguageServerProviderID
    public let version: String
    public let architecture: ServerArchitecture
    public let asset: URL
    public let sha256: String

    public init(provider: LanguageServerProviderID, version: String, architecture: ServerArchitecture,
                asset: URL, sha256: String) {
        self.provider = provider
        self.version = version
        self.architecture = architecture
        self.asset = asset
        self.sha256 = sha256
    }
}

public struct LanguageServerRegistry: Sendable {
    public let providers: [LanguageServerProvider]
    public let releases: [LanguageServerRelease]
    public let releaseMetadata: [LanguageServerReleaseMetadata]

    public init(providers: [LanguageServerProvider], releases: [LanguageServerRelease] = [],
                releaseMetadata: [LanguageServerReleaseMetadata] = []) {
        self.providers = providers
        self.releases = releases
        self.releaseMetadata = releaseMetadata
    }

    public static let builtin = LanguageServerRegistry(providers: [
        .init(id: .kotlin, languages: [.kotlin], executableNames: ["kotlin-language-server"],
              upstream: URL(string: "https://github.com/fwcd/kotlin-language-server")!, prerequisites: [.java]),
        .init(id: .zls, languages: [.zig], executableNames: ["zls"],
              upstream: URL(string: "https://github.com/zigtools/zls")!, prerequisites: [.zig]),
        .init(id: .rustAnalyzer, languages: [.rust], executableNames: ["rust-analyzer"],
              upstream: URL(string: "https://github.com/rust-lang/rust-analyzer")!, prerequisites: [.rustToolchain, .rustSources]),
        .init(id: .clangd, languages: [.cpp], executableNames: ["clangd"],
              upstream: URL(string: "https://github.com/clangd/clangd")!),
        .init(id: .typescript, languages: [.javascript, .typescript], executableNames: ["typescript-language-server"],
              upstream: URL(string: "https://github.com/typescript-language-server/typescript-language-server")!,
              prerequisites: [.node, .typescript]),
        .init(id: .nativeTypeScript, languages: [.javascript, .typescript], executableNames: ["tsc", "tsgo"],
              upstream: URL(string: "https://github.com/microsoft/typescript-go")!),
        .init(id: .wat, languages: [.wasm], executableNames: ["wat_server"],
              upstream: URL(string: "https://github.com/g-plane/wasm-language-tools")!)
    ], releaseMetadata: LanguageServerReleaseMetadata.builtin)

    public func providers(for language: Language) -> [LanguageServerProvider] {
        providers.filter { $0.languages.contains(language) }
    }

    public func provider(_ id: LanguageServerProviderID) -> LanguageServerProvider? {
        providers.first { $0.id == id }
    }

    /// Narrow release URL policy for the initial GitHub-asset catalog. Later
    /// provider-specific npm/toolchain adapters need their own reviewed policy.
    public func validRelease(_ release: LanguageServerRelease) -> Bool {
        guard let provider = provider(release.provider),
              let origin = URLComponents(url: provider.upstream, resolvingAgainstBaseURL: false),
              let asset = URLComponents(url: release.asset, resolvingAgainstBaseURL: false),
              origin.scheme == "https", origin.host == "github.com", asset.scheme == "https",
              asset.host == origin.host, asset.user == nil, asset.password == nil,
              asset.port == nil, asset.query == nil, asset.fragment == nil,
              asset.percentEncodedPath == asset.path,
              !release.version.isEmpty,
              release.version.range(of: #"^v?[0-9][0-9A-Za-z._+-]*$"#, options: .regularExpression) != nil,
              !release.version.contains(".."),
              release.sha256.range(of: #"^[0-9a-fA-F]{64}$"#, options: .regularExpression) != nil
        else { return false }
        let prefix = origin.path + "/releases/download/"
        guard asset.path.hasPrefix(prefix) else { return false }
        let remainder = String(asset.path.dropFirst(prefix.count)).split(separator: "/", omittingEmptySubsequences: false)
        return remainder.count == 2 && remainder[0] == Substring(release.version)
            && remainder[1].range(of: #"^[A-Za-z0-9][A-Za-z0-9._+-]*$"#, options: .regularExpression) != nil
            && !remainder[1].contains("..")
    }
}

/// Dependency injection for offline deterministic discovery. The production
/// adapter finds paths/metadata only; it does not execute a selected server.
public struct LanguageServerDiscovery: Sendable {
    public let candidates: @Sendable (Language) -> [URL]
    public let isExecutable: @Sendable (URL) -> Bool
    public let prerequisite: @Sendable (ServerPrerequisite) -> PrerequisiteAvailability

    public init(candidates: @escaping @Sendable (Language) -> [URL],
                isExecutable: @escaping @Sendable (URL) -> Bool,
                prerequisite: @escaping @Sendable (ServerPrerequisite) -> PrerequisiteAvailability) {
        self.candidates = candidates
        self.isExecutable = isExecutable
        self.prerequisite = prerequisite
    }

    public init(locator: ServerLocator = ServerLocator()) {
        self.init(candidates: { locator.candidates(for: $0) },
                  isExecutable: { locator.isExecutableFile($0.path) },
                  prerequisite: { requirement in
            let tools = ToolFinder(locator: locator)
            switch requirement {
            case .java: return locator.javaHome() == nil ? .missing : .unknown
            case .node: return tools.node() == nil ? .missing : .unknown
            // A workspace-specific toolchain/version check must be explicitly
            // resolved later; a global path alone is not sufficient.
            case .zig, .rustToolchain, .rustSources, .typescript: return .unknown
            }
        })
    }
}

public struct LanguageServerInventory: Equatable, Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case disabled, detected, missing, invalidCustomPath, preferredProviderMissing, invalidProviderPreference
    }
    public enum Origin: String, Codable, Sendable { case custom, external }

    public let language: Language
    public let state: State
    public let provider: LanguageServerProviderID?
    public let path: String?
    public let origin: Origin?
    public let prerequisites: [ServerPrerequisite: PrerequisiteAvailability]
    public let hasReviewedRelease: Bool
    public let releaseMetadata: [LanguageServerReleaseMetadata]
    /// Cached process state written by the existing host; not a liveness probe.
    public let lastKnownProcessStatus: ServerStatus
}

public struct LanguageServerInstallPlan: Equatable, Codable, Sendable {
    public let release: LanguageServerRelease
    public let prerequisites: [ServerPrerequisite: PrerequisiteAvailability]
}

public enum LanguageServerPlanError: Error, Equatable, Sendable {
    case disabled
    case invalidCustomPath
    case existingServer
    case unsupportedProvider
    case noReviewedRelease
    case ambiguousRelease
    case unmetPrerequisite(ServerPrerequisite, PrerequisiteAvailability)
}

public enum LanguageServerOfferTrigger: Equatable, Sendable {
    case command, observedFile
}

/// Shared, offline-only management API for future host and CLI adapters.
/// This actor never installs, launches, executes, removes or replaces binaries.
/// A plan is a value describing reviewed metadata, not consent or execution.
public actor LanguageServerManagement {
    private let settings: SettingsStore
    private let registry: LanguageServerRegistry
    private let discovery: LanguageServerDiscovery
    private let architecture: ServerArchitecture
    private var offered: Set<OfferKey> = []

    private struct OfferKey: Hashable {
        let provider: LanguageServerProviderID
        let workspace: String
    }

    public init(settings: SettingsStore, registry: LanguageServerRegistry = .builtin,
                discovery: LanguageServerDiscovery = .init(), architecture: ServerArchitecture = .current) {
        self.settings = settings
        self.registry = registry
        self.discovery = discovery
        self.architecture = architecture
    }

    private func requirements(_ provider: LanguageServerProvider?) -> [ServerPrerequisite: PrerequisiteAvailability] {
        guard let provider else { return [:] }
        var values: [ServerPrerequisite: PrerequisiteAvailability] = [:]
        for key in provider.prerequisites { values[key] = discovery.prerequisite(key) }
        return values
    }

    private func releases(_ provider: LanguageServerProviderID) -> [LanguageServerRelease] {
        registry.releases.filter { $0.provider == provider && $0.architecture == architecture && registry.validRelease($0) }
    }

    public func status(_ language: Language) -> LanguageServerInventory {
        let providers = registry.providers(for: language)
        let preference = settings.preferredLanguageServerProvider(for: language)
        let preferred = providers.first { $0.id == preference } ?? providers.first
        func result(_ state: LanguageServerInventory.State, provider: LanguageServerProvider?,
                    path: URL? = nil, origin: LanguageServerInventory.Origin? = nil) -> LanguageServerInventory {
            .init(language: language, state: state, provider: provider?.id, path: path?.path, origin: origin,
                  prerequisites: state == .disabled ? [:] : requirements(provider),
                  hasReviewedRelease: provider.map { !releases($0.id).isEmpty } ?? false,
                  releaseMetadata: registry.releaseMetadata.filter { metadata in
                      providers.contains(where: { $0.id == metadata.provider }) &&
                        (metadata.architecture == nil || metadata.architecture == architecture)
                  },
                  lastKnownProcessStatus: settings.status(for: language))
        }
        guard settings.isEnabled(language) else { return result(.disabled, provider: preferred) }
        if let custom = settings.customServerPath(for: language) {
            let path = URL(fileURLWithPath: custom)
            let provider = providers.first { $0.executableNames.contains(path.lastPathComponent) }
            return result(discovery.isExecutable(path) ? .detected : .invalidCustomPath,
                          provider: provider, path: path, origin: .custom)
        }
        if let preference, !providers.contains(where: { $0.id == preference }) {
            return result(.invalidProviderPreference, provider: nil)
        }
        for path in discovery.candidates(language) where discovery.isExecutable(path) {
            guard let provider = providers.first(where: { $0.executableNames.contains(path.lastPathComponent) }),
                  preference == nil || preference == provider.id else { continue }
            return result(.detected, provider: provider, path: path, origin: .external)
        }
        return result(preference == nil ? .missing : .preferredProviderMissing, provider: preferred)
    }

    public func list() -> [LanguageServerInventory] {
        Language.allCases.map(status)
    }

    @discardableResult
    public func setEnabled(_ enabled: Bool, for language: Language) -> LanguageServerInventory {
        settings.setEnabled(enabled, for: language)
        return status(language)
    }

    public func setPreferredProvider(_ provider: LanguageServerProviderID?, for language: Language) throws {
        if let provider, !registry.providers(for: language).contains(where: { $0.id == provider }) {
            throw LanguageServerPlanError.unsupportedProvider
        }
        settings.setPreferredLanguageServerProvider(provider, for: language)
    }

    public func planInstall(_ language: Language, provider requested: LanguageServerProviderID? = nil,
                            version: String? = nil) throws -> LanguageServerInstallPlan {
        let inventory = status(language)
        switch inventory.state {
        case .disabled: throw LanguageServerPlanError.disabled
        case .invalidCustomPath: throw LanguageServerPlanError.invalidCustomPath
        case .detected: throw LanguageServerPlanError.existingServer
        case .invalidProviderPreference: throw LanguageServerPlanError.unsupportedProvider
        case .missing, .preferredProviderMissing: break
        }
        guard let id = requested ?? inventory.provider,
              let provider = registry.providers(for: language).first(where: { $0.id == id }) else {
            throw LanguageServerPlanError.unsupportedProvider
        }
        let matching = releases(id).filter { version == nil || $0.version == version }
        guard !matching.isEmpty else { throw LanguageServerPlanError.noReviewedRelease }
        guard matching.count == 1 else { throw LanguageServerPlanError.ambiguousRelease }
        let prerequisites = requirements(provider)
        for key in provider.prerequisites {
            let value = prerequisites[key] ?? .unknown
            guard value == .present else { throw LanguageServerPlanError.unmetPrerequisite(key, value) }
        }
        return .init(release: matching[0], prerequisites: prerequisites)
    }

    /// Returns one offer per family/workspace per manager lifetime. This only
    /// supplies a UI decision; it does not observe file events or imply install.
    public func shouldOffer(_ language: Language, workspace: String, trigger: LanguageServerOfferTrigger) -> Bool {
        if trigger == .observedFile, !settings.proactiveLanguageServerOffers { return false }
        let inventory = status(language)
        guard inventory.state == .missing || inventory.state == .preferredProviderMissing,
              let provider = inventory.provider else { return false }
        return offered.insert(.init(provider: provider, workspace: workspace)).inserted
    }
}
