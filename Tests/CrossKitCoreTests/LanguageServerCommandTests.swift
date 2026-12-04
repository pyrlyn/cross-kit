import Foundation
import XCTest
@testable import CrossKitCore

final class LanguageServerCommandTests: XCTestCase {
    private func manager(architecture: ServerArchitecture = .arm64) -> LanguageServerManagement {
        let name = "CrossKit.LSPCommandTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return LanguageServerManagement(settings: SettingsStore(defaults: defaults),
            discovery: .init(candidates: { _ in [] }, isExecutable: { _ in false }, prerequisite: { _ in .unknown }),
            architecture: architecture)
    }

    func testParserFixedSharedCommands() throws {
        XCTAssertEqual(try LanguageServerCommandParser.parse(["list", "--json"]).command, .list)
        XCTAssertEqual(try LanguageServerCommandParser.parse(["status"]).command, .status(nil))
        XCTAssertEqual(try LanguageServerCommandParser.parse(["status", "kotlin"]).command, .status(.kotlin))
        XCTAssertEqual(try LanguageServerCommandParser.parse(["enable", "javascript"]).command, .enable(.javascript))
        XCTAssertEqual(try LanguageServerCommandParser.parse(["disable", "typescript"]).command, .disable(.typescript))
        XCTAssertEqual(try LanguageServerCommandParser.parse(["install", "wasm", "--version", "v0.12.0", "--dry-run"]).command,
                       .planInstall(.wasm, provider: nil, version: "v0.12.0"))
        XCTAssertEqual(try LanguageServerCommandParser.parse(["uninstall", "rust", "--dry-run"]).command, .planUninstall(.rust))
    }

    func testParserRefusesMutationAndArbitraryArguments() {
        for args in [["install", "wasm"], ["uninstall", "rust"], ["install", "kotlin", "--dry-run", "--url", "https://example.com"],
                     ["install", "zig", "--dry-run", "--version", "latest"], ["list", "extra"], ["enable", "unknown"]] {
            XCTAssertThrowsError(try LanguageServerCommandParser.parse(args), "\(args)")
        }
    }

    func testMetadataForEveryProviderButNoInstallableRelease() async {
        let registry = LanguageServerRegistry.builtin
        XCTAssertEqual(Set(registry.releaseMetadata.map(\.provider)), Set(LanguageServerProviderID.allCases))
        XCTAssertTrue(registry.releases.isEmpty)
        XCTAssertNil(registry.releaseMetadata.first { $0.provider == .kotlin }?.sha256)
        let command = LanguageServerCommandService(manager: manager())
        let status = await command.execute(.status(.wasm))
        XCTAssertEqual(status.inventory.first?.releaseMetadata.count, 1)
        XCTAssertEqual(status.inventory.first?.releaseMetadata.first?.architecture, .arm64)
        XCTAssertEqual(status.inventory.first?.releaseMetadata.first?.version, "v0.12.0")
        XCTAssertFalse(status.inventory.first?.hasReviewedRelease ?? true)
        let plan = await command.execute(.planInstall(.wasm, provider: nil, version: "v0.12.0"))
        XCTAssertEqual(plan.outcome, .blocked)
        XCTAssertEqual(plan.reason, "noReviewedRelease")
        XCTAssertNil(plan.plan)
    }

    func testSharedServiceEnablementAndDryRunUninstall() async {
        let service = LanguageServerCommandService(manager: manager())
        let disabled = await service.execute(.disable(.javascript))
        XCTAssertEqual(disabled.inventory.first?.state, .disabled)
        let independent = await service.execute(.status(.typescript))
        XCTAssertEqual(independent.inventory.first?.state, .missing)
        let enabled = await service.execute(.enable(.javascript))
        XCTAssertEqual(enabled.inventory.first?.state, .missing)
        let uninstall = await service.execute(.planUninstall(.javascript))
        XCTAssertEqual(uninstall.outcome, .blocked)
        XCTAssertEqual(uninstall.reason, "managedReceiptRequired")
        let list = await service.execute(.list)
        XCTAssertEqual(list.inventory.count, 7)
        XCTAssertNoThrow(try JSONEncoder().encode(list))
    }
}
