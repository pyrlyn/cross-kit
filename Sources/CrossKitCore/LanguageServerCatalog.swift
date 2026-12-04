import Foundation

/// Publisher metadata is not a verified installation pin. It can be shown
/// in a local review UI, but cannot authorize downloading or launching.
public struct LanguageServerReleaseMetadata: Equatable, Codable, Sendable {
    public enum Gate: String, Codable, Sendable {
        case artifactProbeRequired, toolchainCompatibilityRequired, checksumMissing
        case architectureUnverified, packageAdapterRequired
    }
    public let provider: LanguageServerProviderID
    public let version: String
    public let architecture: ServerArchitecture?
    public let releasePage: URL
    public let asset: URL?
    public let sha256: String?
    public let bytes: Int?
    public let gate: Gate
    public let note: String

    public static let builtin: [Self] = [
        metadata(.kotlin, "1.3.13", repo: "fwcd/kotlin-language-server", asset: "server.zip",
                 bytes: 87_291_855, gate: .checksumMissing, note: "Publisher release has no asset digest; JDK compatibility must be checked."),
        metadata(.zls, "0.17.0", repo: "zigtools/zls", arch: .arm64, asset: "zls-aarch64-macos.tar.xz",
                 sha: "2e451358b4f7e2d4b1fccb65db177dbb321c5a98e95f67e09aa72d6ecfb39d20", bytes: 1_045_676,
                 gate: .toolchainCompatibilityRequired, note: "Requires compatible Zig 0.17.0; verify workspace pair and upstream signature."),
        metadata(.zls, "0.17.0", repo: "zigtools/zls", arch: .x86_64, asset: "zls-x86_64-macos.tar.xz",
                 sha: "0801481ebf0027620db6729968c069401c7b80f376d35f9f91f480d72c393523", bytes: 1_214_848,
                 gate: .toolchainCompatibilityRequired, note: "Requires compatible Zig 0.17.0; verify workspace pair and upstream signature."),
        metadata(.rustAnalyzer, "2026-11-30", repo: "rust-lang/rust-analyzer", arch: .arm64, asset: "rust-analyzer-aarch64-apple-darwin.gz",
                 sha: "117f70bf115bb3a280606e1b38d72ebf3782c8ba47d1ed1c71c58d302c2f047a", bytes: 14_382_831,
                 gate: .toolchainCompatibilityRequired, note: "Standalone release; prefer the workspace's existing rustup component, verify Rust/rust-src compatibility."),
        metadata(.rustAnalyzer, "2026-11-30", repo: "rust-lang/rust-analyzer", arch: .x86_64, asset: "rust-analyzer-x86_64-apple-darwin.gz",
                 sha: "99e52ed45f12012fd008b3060c03613aecf27088fcf7f7cad40fcd6a6b675e41", bytes: 15_061_747,
                 gate: .toolchainCompatibilityRequired, note: "Standalone release; prefer the workspace's existing rustup component, verify Rust/rust-src compatibility."),
        metadata(.clangd, "23.1.0", repo: "clangd/clangd", asset: "clangd-mac-23.1.0.zip",
                 sha: "1082e6638223b785ca2daf0939f13afcd0bb95c84ee9a4bbaff4745365159253", bytes: 100_060_151,
                 gate: .architectureUnverified, note: "Generic macOS asset; verify supported architecture and binary layout before offering download."),
        metadata(.typescript, "v6.1.0", repo: "typescript-language-server/typescript-language-server",
                 gate: .packageAdapterRequired, note: "No GitHub release asset; pinned npm dependency/integrity adapter required. Node >=22.22.2 per tag package.json."),
        metadata(.nativeTypeScript, "v7.0.2", repo: "microsoft/TypeScript", arch: .arm64, asset: "typescript-darwin-arm64.tgz",
                 sha: "902e2fe1cf0799198ef902c6b8c310a450fef629a6baba41d45641ef75c04ebd", bytes: 9_270_373,
                 gate: .packageAdapterRequired, note: "Native package artifact; verify exact launcher layout and LSP capabilities before activation."),
        metadata(.nativeTypeScript, "v7.0.2", repo: "microsoft/TypeScript", arch: .x86_64, asset: "typescript-darwin-x64.tgz",
                 sha: "eba158cb54050f723d5ff781438f33de5640054440bb4f2bd170cfe9bc2eb551", bytes: 10_057_523,
                 gate: .packageAdapterRequired, note: "Native package artifact; verify exact launcher layout and LSP capabilities before activation."),
        metadata(.wat, "v0.12.0", repo: "g-plane/wasm-language-tools", arch: .arm64, asset: "wat_server-arm64-macos.zip",
                 sha: "8eb5135485c562c7d9ea7f878cbcdb369d706458c67768cac9e5d5c3037a11a7", bytes: 1_542_579,
                 gate: .artifactProbeRequired, note: "Publisher digest recorded; binary layout and isolated initialize/shutdown still unverified."),
        metadata(.wat, "v0.12.0", repo: "g-plane/wasm-language-tools", arch: .x86_64, asset: "wat_server-x86_64-macos.zip",
                 sha: "a805792a9bfab3b6c28e451bc739c44b09f5423a28171a3c649d370628ebac97", bytes: 1_599_539,
                 gate: .artifactProbeRequired, note: "Publisher digest recorded; binary layout and isolated initialize/shutdown still unverified.")
    ]

    private static func metadata(_ provider: LanguageServerProviderID, _ version: String, repo: String,
                                 arch: ServerArchitecture? = nil, asset: String? = nil, sha: String? = nil,
                                 bytes: Int? = nil, gate: Gate, note: String) -> Self {
        let base = "https://github.com/\(repo)/releases"
        return .init(provider: provider, version: version, architecture: arch,
                     releasePage: URL(string: "\(base)/tag/\(version)")!,
                     asset: asset.flatMap { URL(string: "\(base)/download/\(version)/\($0)") },
                     sha256: sha, bytes: bytes, gate: gate, note: note)
    }
}
