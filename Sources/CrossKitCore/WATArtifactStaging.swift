import Foundation
import CryptoKit
import Darwin

public struct WATStagingPlan: Equatable, Sendable {
    public let version: String
    public let architecture: ServerArchitecture
    public let asset: URL
    public let archiveBytes: Int
    public let sha256: String
    internal init(version: String, architecture: ServerArchitecture, asset: URL, archiveBytes: Int, sha256: String) {
        self.version = version; self.architecture = architecture; self.asset = asset
        self.archiveBytes = archiveBytes; self.sha256 = sha256
    }

    public static func pinned(_ architecture: ServerArchitecture) -> Self? {
        guard let metadata = LanguageServerReleaseMetadata.builtin.first(where: {
            $0.provider == .wat && $0.architecture == architecture
        }), let asset = metadata.asset, let bytes = metadata.bytes, let sha = metadata.sha256 else { return nil }
        return .init(version: metadata.version, architecture: architecture, asset: asset, archiveBytes: bytes, sha256: sha)
    }
}

public enum WATStagingError: Error, Equatable, Sendable {
    case unreviewedPlan, consentRequired, invalidConsent, invalidArtifact, digestMismatch
    case invalidArchive, extractionFailed, wrongArchitecture
}

/// Opaque one-use approval for an exact staging plan, not permission to
/// download, install, launch or modify an external language server.
public struct WATStagingConsent: Equatable, Sendable {
    fileprivate let token: UUID
}

public struct WATStagedArtifact: Sendable {
    public let directory: URL
    public let binary: URL
    public let sha256: String
    public let bytes: Int
    public let plan: WATStagingPlan
}

/// The first provider's verified-byte staging gate only. Network, persistent
/// publication, executable launch, ownership receipts and uninstall are absent.
public actor WATArtifactStager {
    private let plans: [WATStagingPlan]
    private struct Approval { let plan: WATStagingPlan; let expires: Date }
    private struct DirectoryIdentity: Equatable { let device: NSNumber; let inode: NSNumber }
    private var approvals: [UUID: Approval] = [:]
    private var stagingDirectories: [URL: DirectoryIdentity] = [:]
    private static let archiveLimit = 4 * 1024 * 1024
    private static let memberLimit = 32 * 1024 * 1024

    public init() { plans = [.arm64, .x86_64].compactMap(WATStagingPlan.pinned) }
    internal init(testPlans: [WATStagingPlan]) { plans = testPlans }

    /// The caller must have presented this exact plan and received an
    /// explicit affirmative action. No automatic approval from file opening.
    public func approve(_ plan: WATStagingPlan, userConfirmed: Bool) throws -> WATStagingConsent {
        guard plans.contains(plan) else { throw WATStagingError.unreviewedPlan }
        guard userConfirmed else { throw WATStagingError.consentRequired }
        let token = UUID()
        approvals[token] = Approval(plan: plan, expires: Date().addingTimeInterval(300))
        return .init(token: token)
    }

    public func cancel(_ consent: WATStagingConsent) {
        approvals[consent.token] = nil
    }

    /// Reads one already obtained exact artifact. The staged copy is private,
    /// never executable, and no external path is used for extraction.
    public func stage(artifact: URL, plan: WATStagingPlan, consent: WATStagingConsent) throws -> WATStagedArtifact {
        guard let approval = approvals.removeValue(forKey: consent.token), approval.plan == plan,
              approval.expires >= Date() else { throw WATStagingError.invalidConsent }
        guard plans.contains(plan), plan.archiveBytes > 0, plan.archiveBytes <= Self.archiveLimit else {
            throw WATStagingError.unreviewedPlan
        }
        guard artifact.isFileURL else { throw WATStagingError.invalidArtifact }
        let fd = open(artifact.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw WATStagingError.invalidArtifact }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_size == plan.archiveBytes else { throw WATStagingError.invalidArtifact }
        // Bound read even if an input is changed concurrently. Only verified
        // Data bytes are written into the private staging directory.
        guard let bytes = try handle.read(upToCount: plan.archiveBytes + 1),
              bytes.count == plan.archiveBytes, try handle.read(upToCount: 1)?.isEmpty != false else {
            throw WATStagingError.invalidArtifact
        }
        guard Self.digest(bytes) == plan.sha256.lowercased() else { throw WATStagingError.digestMismatch }
        let member = try ZIPLayout.watMember(in: bytes, memberLimit: Self.memberLimit)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CrossKit-WAT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        var keep = false
        defer { if !keep { try? FileManager.default.removeItem(at: root) } }
        let archive = root.appendingPathComponent("verified.zip")
        try bytes.write(to: archive, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archive.path)
        // unzip streams exactly the validated member to stdout, never extracts
        // paths or archive metadata onto the filesystem.
        let extracted = try Self.extract(archive: archive, member: member)
        guard Self.architecture(of: extracted) == plan.architecture else { throw WATStagingError.wrongArchitecture }
        let binary = root.appendingPathComponent("wat_server")
        try extracted.write(to: binary, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: binary.path)
        stagingDirectories[root] = try Self.directoryIdentity(root)
        keep = true
        return .init(directory: root, binary: binary, sha256: Self.digest(extracted), bytes: extracted.count, plan: plan)
    }

    /// Only discard a scratch directory created by this actor; not user paths.
    public func discard(_ artifact: WATStagedArtifact) throws {
        guard let expected = stagingDirectories[artifact.directory] else { return }
        guard try Self.directoryIdentity(artifact.directory) == expected else { throw WATStagingError.invalidArtifact }
        try FileManager.default.removeItem(at: artifact.directory)
        stagingDirectories[artifact.directory] = nil
    }

    private static func directoryIdentity(_ url: URL) throws -> DirectoryIdentity {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber else { throw WATStagingError.invalidArtifact }
        return .init(device: device, inode: inode)
    }

    internal static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    internal static func architecture(of bytes: Data) -> ServerArchitecture? {
        // Thin little-endian 64-bit Mach-O executable only; universal/unknown
        // architecture stays blocked until separately reviewed.
        guard bytes.count >= 32, bytes.u32(0) == 0xfeedfacf, bytes.u32(12) == 2 else { return nil }
        switch bytes.u32(4) {
        case 0x0100000c: return .arm64
        case 0x01000007: return .x86_64
        default: return nil
        }
    }

    private static func extract(archive: URL, member: ZIPLayout.Member) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", archive.path, member.name]
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "C", "LC_ALL": "C"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timer = DispatchSource.makeTimerSource()
        timer.schedule(deadline: .now() + 15)
        timer.setEventHandler { if process.isRunning { process.terminate() } }
        timer.resume()
        defer { timer.cancel() }
        var output = Data()
        do {
            while let chunk = try pipe.fileHandleForReading.read(upToCount: 64 * 1024), !chunk.isEmpty {
                guard output.count <= member.bytes - chunk.count else {
                    if process.isRunning { process.terminate() }
                    throw WATStagingError.extractionFailed
                }
                output.append(chunk)
            }
        } catch {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
            throw error
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, output.count == member.bytes else { throw WATStagingError.extractionFailed }
        return output
    }
}

/// Narrow ZIP central-directory inspection. No filesystem extraction is
/// performed; only one regular executable member can be streamed by name.
/// Reject unknown/special/ambiguous names even when the publisher digest matches.
internal enum ZIPLayout {
    struct Member { let name: String; let bytes: Int }

    static func watMember(in bytes: Data, memberLimit: Int) throws -> Member {
        guard bytes.count >= 22 else { throw WATStagingError.invalidArchive }
        let start = max(0, bytes.count - 65_557)
        guard let end = stride(from: bytes.count - 22, through: start, by: -1).first(where: {
            bytes.u32($0) == 0x06054b50 && $0 + 22 + Int(bytes.u16($0 + 20)) == bytes.count
        }), bytes.u16(end + 4) == 0, bytes.u16(end + 6) == 0,
              bytes.u16(end + 8) == bytes.u16(end + 10) else { throw WATStagingError.invalidArchive }
        let count = Int(bytes.u16(end + 10))
        var offset = Int(bytes.u32(end + 16))
        let size = Int(bytes.u32(end + 12))
        let centralStart = offset
        guard count > 0, count <= 64, offset <= end, size == end - offset else { throw WATStagingError.invalidArchive }
        var names: Set<String> = []
        var selected: Member?
        var total = 0
        for _ in 0..<count {
            guard offset <= end - 46, bytes.u32(offset) == 0x02014b50 else { throw WATStagingError.invalidArchive }
            let flags = bytes.u16(offset + 8), method = bytes.u16(offset + 10)
            let compressed = Int(bytes.u32(offset + 20)), expanded = Int(bytes.u32(offset + 24))
            let nameBytes = Int(bytes.u16(offset + 28)), extra = Int(bytes.u16(offset + 30)), comment = Int(bytes.u16(offset + 32))
            let entryEnd = offset + 46 + nameBytes + extra + comment
            guard flags & 1 == 0, method == 0 || method == 8, entryEnd <= end, nameBytes > 0,
                  let name = String(data: bytes.subdata(in: offset + 46..<offset + 46 + nameBytes), encoding: .utf8),
                  name.range(of: #"^[A-Za-z0-9][A-Za-z0-9._+/-]*$"#, options: .regularExpression) != nil,
                  !name.split(separator: "/", omittingEmptySubsequences: false).dropLast(name.hasSuffix("/") ? 1 : 0)
                    .contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
                  names.insert(name).inserted, expanded <= memberLimit, total <= memberLimit - expanded,
                  bytes.u16(offset + 34) == 0 else { throw WATStagingError.invalidArchive }
            total += expanded
            let directory = name.hasSuffix("/")
            let madeBy = bytes.u16(offset + 4) >> 8
            if madeBy == 3 { // Unix external mode
                let kind = (bytes.u32(offset + 38) >> 16) & 0xF000
                guard kind == 0 || kind == (directory ? 0x4000 : 0x8000) else { throw WATStagingError.invalidArchive }
            }
            let local = Int(bytes.u32(offset + 42))
            guard local <= centralStart - 30, local < centralStart, bytes.u32(local) == 0x04034b50,
                  bytes.u16(local + 6) == flags, bytes.u16(local + 8) == method,
                  Int(bytes.u16(local + 26)) == nameBytes else { throw WATStagingError.invalidArchive }
            let payload = local + 30 + nameBytes + Int(bytes.u16(local + 28))
            guard payload <= centralStart, compressed <= centralStart - payload,
                  bytes.subdata(in: local + 30..<local + 30 + nameBytes) == Data(name.utf8) else {
                throw WATStagingError.invalidArchive
            }
            if !directory, name.split(separator: "/").last == "wat_server" {
                guard selected == nil, expanded > 0 else { throw WATStagingError.invalidArchive }
                selected = .init(name: name, bytes: expanded)
            }
            offset = entryEnd
        }
        guard offset == end, let selected else { throw WATStagingError.invalidArchive }
        return selected
    }
}

private extension Data {
    func u16(_ offset: Int) -> UInt16 {
        UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }
    func u32(_ offset: Int) -> UInt32 {
        UInt32(u16(offset)) | UInt32(u16(offset + 2)) << 16
    }
}
