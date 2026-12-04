import Foundation
import XCTest
@testable import CrossKitCore

final class WATArtifactStagingTests: XCTestCase {
    private func fixture(_ architecture: ServerArchitecture = .arm64) throws -> (URL, WATStagingPlan) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CrossKit-WAT-Test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        var image = Data(repeating: 0, count: 64)
        image.replaceSubrange(0..<4, with: [0xcf, 0xfa, 0xed, 0xfe])
        image.replaceSubrange(4..<8, with: architecture == .arm64 ? [0x0c, 0, 0, 1] : [7, 0, 0, 1])
        image[12] = 2
        let binary = root.appendingPathComponent("wat_server")
        try image.write(to: binary)
        let archive = root.appendingPathComponent("fixture.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-j", archive.path, binary.path]
        try process.run(); process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let bytes = try Data(contentsOf: archive)
        return (archive, .init(version: "v0.0.1", architecture: architecture,
                               asset: URL(string: "https://github.com/g-plane/wasm-language-tools/releases/download/v0.0.1/fixture.zip")!,
                               archiveBytes: bytes.count, sha256: WATArtifactStager.digest(bytes)))
    }

    func testExactApprovalOneUseAndNonExecutableStage() async throws {
        let (archive, plan) = try fixture()
        let stager = WATArtifactStager(testPlans: [plan])
        do {
            _ = try await stager.approve(plan, userConfirmed: false)
            XCTFail("approval was not affirmative")
        } catch { XCTAssertEqual(error as? WATStagingError, .consentRequired) }
        let consent = try await stager.approve(plan, userConfirmed: true)
        let result = try await stager.stage(artifact: archive, plan: plan, consent: consent)
        XCTAssertEqual(result.bytes, 64)
        XCTAssertFalse(FileManager.default.isExecutableFile(atPath: result.binary.path))
        XCTAssertEqual(WATArtifactStager.architecture(of: try Data(contentsOf: result.binary)), .arm64)
        do {
            _ = try await stager.stage(artifact: archive, plan: plan, consent: consent)
            XCTFail("consent reused")
        } catch { XCTAssertEqual(error as? WATStagingError, .invalidConsent) }
        try await stager.discard(result)
        XCTAssertFalse(FileManager.default.fileExists(atPath: result.directory.path))
    }

    func testChangedDigestAndWrongArchitectureRefused() async throws {
        let (archive, plan) = try fixture()
        let wrong = WATStagingPlan(version: plan.version, architecture: .x86_64, asset: plan.asset,
                                   archiveBytes: plan.archiveBytes, sha256: plan.sha256)
        let digestMismatch = WATStagingPlan(version: plan.version, architecture: .arm64, asset: plan.asset,
                                           archiveBytes: plan.archiveBytes, sha256: String(repeating: "0", count: 64))
        let stager = WATArtifactStager(testPlans: [wrong, digestMismatch])
        for (candidate, expected) in [(wrong, WATStagingError.wrongArchitecture), (digestMismatch, .digestMismatch)] {
            let consent = try await stager.approve(candidate, userConfirmed: true)
            do {
                _ = try await stager.stage(artifact: archive, plan: candidate, consent: consent)
                XCTFail("invalid artifact staged")
            } catch { XCTAssertEqual(error as? WATStagingError, expected) }
        }
    }

    func testCancellationAndUnknownPlanRefused() async throws {
        let (archive, plan) = try fixture()
        let stager = WATArtifactStager(testPlans: [plan])
        let consent = try await stager.approve(plan, userConfirmed: true)
        await stager.cancel(consent)
        do {
            _ = try await stager.stage(artifact: archive, plan: plan, consent: consent)
            XCTFail("cancelled consent used")
        } catch { XCTAssertEqual(error as? WATStagingError, .invalidConsent) }
        let other = WATArtifactStager()
        do {
            _ = try await other.approve(plan, userConfirmed: true)
            XCTFail("unreviewed plan accepted")
        } catch { XCTAssertEqual(error as? WATStagingError, .unreviewedPlan) }
    }

    func testInvalidArchiveAndSymlinkInputRefused() async throws {
        let (archive, plan) = try fixture()
        let alias = archive.deletingLastPathComponent().appendingPathComponent("alias.zip")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: archive)
        let stager = WATArtifactStager(testPlans: [plan])
        let consent = try await stager.approve(plan, userConfirmed: true)
        do {
            _ = try await stager.stage(artifact: alias, plan: plan, consent: consent)
            XCTFail("symlink accepted")
        } catch { XCTAssertEqual(error as? WATStagingError, .invalidArtifact) }
        XCTAssertThrowsError(try ZIPLayout.watMember(in: Data(repeating: 0, count: 64), memberLimit: 1024))
        let original = try Data(contentsOf: archive)
        XCTAssertThrowsError(try ZIPLayout.watMember(in: original, memberLimit: 1))
    }

    func testArchiveMemberSymlinkAndAmbiguousExecutableRefused() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CrossKit-WAT-Layout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("ordinary")
        try Data([1, 2, 3]).write(to: target)
        let alias = root.appendingPathComponent("wat_server")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
        func zip(_ name: String, _ arguments: [String]) throws -> Data {
            let archive = root.appendingPathComponent(name)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            process.currentDirectoryURL = root
            process.arguments = ["-q"] + arguments + [archive.path, "wat_server"]
            try process.run(); process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            return try Data(contentsOf: archive)
        }
        XCTAssertThrowsError(try ZIPLayout.watMember(in: zip("symlink.zip", ["-y"]), memberLimit: 1024))
        try FileManager.default.removeItem(at: alias) // only this generated test alias
        try Data([1]).write(to: alias)
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data([2]).write(to: nested.appendingPathComponent("wat_server"))
        let archive = root.appendingPathComponent("ambiguous.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = root
        process.arguments = ["-q", archive.path, "wat_server", "nested/wat_server"]
        try process.run(); process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertThrowsError(try ZIPLayout.watMember(in: Data(contentsOf: archive), memberLimit: 1024))
    }

    /// Hosted-only, explicit pinned release input. The verified binary stays
    /// non-executable; no language server launch or persistent installation.
    func testHostedPinnedWATArtifact() async throws {
        guard let path = ProcessInfo.processInfo.environment["CROSSKIT_WAT_PROBE_ARTIFACT"] else {
            throw XCTSkip("hosted pinned artifact probe only")
        }
        let plan = try XCTUnwrap(WATStagingPlan.pinned(.current))
        let stager = WATArtifactStager()
        let consent = try await stager.approve(plan, userConfirmed: true) // explicit ephemeral CI fixture gate
        let artifact = try await stager.stage(artifact: URL(fileURLWithPath: path), plan: plan, consent: consent)
        XCTAssertGreaterThan(artifact.bytes, 32)
        XCTAssertFalse(FileManager.default.isExecutableFile(atPath: artifact.binary.path))
        XCTAssertEqual(WATArtifactStager.architecture(of: try Data(contentsOf: artifact.binary)), .current)
        print("Verified WAT \(plan.version) \(plan.architecture.rawValue), \(artifact.bytes) staged bytes, SHA-256 \(artifact.sha256); not executed")
        try await stager.discard(artifact)
    }
}
