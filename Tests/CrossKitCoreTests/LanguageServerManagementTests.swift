import Foundation
import XCTest
@testable import CrossKitCore

final class LanguageServerManagementTests: XCTestCase {
    private func settings() -> SettingsStore {
        let name = "CrossKit.LSPTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return SettingsStore(defaults: defaults)
    }

    private func discovery(paths: [Language: [String]] = [:], executable: Set<String> = [],
                           prerequisites: [ServerPrerequisite: PrerequisiteAvailability] = [:]) -> LanguageServerDiscovery {
        .init(candidates: { language in (paths[language] ?? []).map { URL(fileURLWithPath: $0) } },
              isExecutable: { executable.contains($0.path) },
              prerequisite: { prerequisites[$0] ?? .unknown })
    }

    private func release(provider: LanguageServerProviderID = .kotlin, version: String = "v1.2.3",
                         architecture: ServerArchitecture = .arm64, url: String? = nil,
                         digest: String = String(repeating: "a", count: 64)) -> LanguageServerRelease {
        let origin = LanguageServerRegistry.builtin.provider(provider)!.upstream.absoluteString
        return .init(provider: provider, version: version, architecture: architecture,
                     asset: URL(string: url ?? "\(origin)/releases/download/\(version)/server.zip")!, sha256: digest)
    }

    func testRegistryCoversEveryLanguageAndSharedFamilies() {
        let registry = LanguageServerRegistry.builtin
        XCTAssertEqual(Set(registry.providers.flatMap(\.languages)), Set(Language.allCases))
        XCTAssertEqual(registry.providers(for: .javascript).map(\.id), [.typescript, .nativeTypeScript])
        XCTAssertEqual(registry.providers(for: .typescript).map(\.id), [.typescript, .nativeTypeScript])
        XCTAssertTrue(registry.releases.isEmpty, "no unaudited download pins shipped")
    }

    func testStatusDetectsExternalAndNativeAndCustomAuthority() async {
        let settings = settings()
        let manager = LanguageServerManagement(settings: settings, discovery: discovery(
            paths: [.kotlin: ["/fake/kotlin-language-server"], .typescript: ["/fake/tsc"]],
            executable: ["/fake/kotlin-language-server", "/fake/tsc", "/custom/renamed"]))
        settings.writeStatus(.init(state: .running, pid: 123), for: .kotlin)
        let all = await manager.list()
        XCTAssertEqual(all.count, 7)
        XCTAssertEqual(all.first { $0.language == .kotlin }?.lastKnownProcessStatus.pid, 123)
        XCTAssertEqual(all.first { $0.language == .kotlin }?.origin, .external)
        XCTAssertEqual(all.first { $0.language == .typescript }?.provider, .nativeTypeScript)
        settings.setCustomServerPath("/custom/missing", for: .kotlin)
        var value = await manager.status(.kotlin)
        XCTAssertEqual(value.state, .invalidCustomPath)
        XCTAssertEqual(value.origin, .custom)
        settings.setCustomServerPath("/custom/renamed", for: .kotlin)
        value = await manager.status(.kotlin)
        XCTAssertEqual(value.state, .detected)
        XCTAssertEqual(value.path, "/custom/renamed")
        XCTAssertNil(value.provider, "renamed custom binary family is not inferred")
    }

    func testSettingsAndPreferenceAreIndependentPerLanguage() async throws {
        let settings = settings()
        let manager = LanguageServerManagement(settings: settings, discovery: discovery(
            paths: [.javascript: ["/fake/typescript-language-server"], .typescript: ["/fake/typescript-language-server"]],
            executable: ["/fake/typescript-language-server"]))
        let disabled = await manager.setEnabled(false, for: .javascript)
        XCTAssertEqual(disabled.state, .disabled)
        XCTAssertTrue(settings.isEnabled(.typescript))
        try await manager.setPreferredProvider(.nativeTypeScript, for: .typescript)
        let preferred = await manager.status(.typescript)
        XCTAssertEqual(preferred.state, .preferredProviderMissing)
        XCTAssertEqual(preferred.provider, .nativeTypeScript)
        XCTAssertNil(settings.preferredLanguageServerProvider(for: .javascript))
        do {
            try await manager.setPreferredProvider(.zls, for: .kotlin)
            XCTFail("foreign provider accepted")
        } catch { XCTAssertEqual(error as? LanguageServerPlanError, .unsupportedProvider) }
        settings.setPreferredLanguageServerProvider(.zls, for: .kotlin)
        let invalid = await manager.status(.kotlin)
        XCTAssertEqual(invalid.state, .invalidProviderPreference)
        settings.resetToDefaults(for: .typescript)
        XCTAssertNil(settings.preferredLanguageServerProvider(for: .typescript))
    }

    func testOffersExplicitAndOptInProactiveDeduplicateSharedServer() async {
        let settings = settings()
        let manager = LanguageServerManagement(settings: settings, discovery: discovery())
        let proactiveBefore = await manager.shouldOffer(.kotlin, workspace: "/p", trigger: .observedFile)
        XCTAssertFalse(proactiveBefore)
        let explicit = await manager.shouldOffer(.kotlin, workspace: "/p", trigger: .command)
        XCTAssertTrue(explicit)
        let duplicate = await manager.shouldOffer(.kotlin, workspace: "/p", trigger: .command)
        XCTAssertFalse(duplicate)
        settings.proactiveLanguageServerOffers = true
        let first = await manager.shouldOffer(.javascript, workspace: "/p", trigger: .observedFile)
        let shared = await manager.shouldOffer(.typescript, workspace: "/p", trigger: .observedFile)
        let another = await manager.shouldOffer(.typescript, workspace: "/q", trigger: .observedFile)
        XCTAssertTrue(first); XCTAssertFalse(shared); XCTAssertTrue(another)
        settings.setEnabled(false, for: .rust)
        let disabled = await manager.shouldOffer(.rust, workspace: "/p", trigger: .command)
        XCTAssertFalse(disabled)
    }

    func testCatalogValidationStrictPinsAndArchitecture() {
        let registry = LanguageServerRegistry.builtin
        XCTAssertTrue(registry.validRelease(release()))
        XCTAssertFalse(registry.validRelease(release(version: "latest")))
        XCTAssertFalse(registry.validRelease(release(digest: "abc")))
        XCTAssertFalse(registry.validRelease(release(url: "https://evil.example/fwcd/kotlin-language-server/releases/download/v1.2.3/server.zip")))
        XCTAssertFalse(registry.validRelease(release(url: "https://github.com/other/repo/releases/download/v1.2.3/server.zip")))
        XCTAssertFalse(registry.validRelease(release(url: "https://github.com/fwcd/kotlin-language-server/releases/download/v1.2.3/../server.zip")))
        XCTAssertFalse(registry.validRelease(release(url: "https://github.com/fwcd/kotlin-language-server/releases/download/v1.2.3/server.zip?x=1")))
    }

    func testPlanRequiresExactReviewedPinAndPrerequisites() async throws {
        let registry = LanguageServerRegistry(providers: LanguageServerRegistry.builtin.providers,
                                              releases: [release(), release(version: "v2.0.0", architecture: .x86_64)])
        let manager = LanguageServerManagement(settings: settings(), registry: registry,
                                               discovery: discovery(prerequisites: [.java: .present]), architecture: .arm64)
        let plan = try await manager.planInstall(.kotlin, version: "v1.2.3")
        XCTAssertEqual(plan.release, release())
        do {
            _ = try await manager.planInstall(.kotlin, version: "v2.0.0")
            XCTFail("wrong arch accepted")
        } catch { XCTAssertEqual(error as? LanguageServerPlanError, .noReviewedRelease) }
        let unknown = LanguageServerManagement(settings: settings(), registry: registry, discovery: discovery(), architecture: .arm64)
        do {
            _ = try await unknown.planInstall(.kotlin)
            XCTFail("unknown prerequisite approved")
        } catch { XCTAssertEqual(error as? LanguageServerPlanError, .unmetPrerequisite(.java, .unknown)) }
        let missing = LanguageServerManagement(settings: settings(), discovery: discovery(), architecture: .arm64)
        do {
            _ = try await missing.planInstall(.kotlin)
            XCTFail("unreviewed release approved")
        } catch { XCTAssertEqual(error as? LanguageServerPlanError, .noReviewedRelease) }
    }

    func testPlanDoesNotReplaceDetectedOrInvalidCustomServer() async {
        let settings = settings()
        let registry = LanguageServerRegistry(providers: LanguageServerRegistry.builtin.providers, releases: [release()])
        let manager = LanguageServerManagement(settings: settings, registry: registry,
            discovery: discovery(paths: [.kotlin: ["/fake/kotlin-language-server"]],
                                 executable: ["/fake/kotlin-language-server"], prerequisites: [.java: .present]), architecture: .arm64)
        do {
            _ = try await manager.planInstall(.kotlin)
            XCTFail("existing server replacement planned")
        } catch { XCTAssertEqual(error as? LanguageServerPlanError, .existingServer) }
        settings.setCustomServerPath("/missing/custom", for: .kotlin)
        do {
            _ = try await manager.planInstall(.kotlin)
            XCTFail("invalid custom path silently replaced")
        } catch { XCTAssertEqual(error as? LanguageServerPlanError, .invalidCustomPath) }
    }
}
