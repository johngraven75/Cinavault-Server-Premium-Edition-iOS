import Foundation

/// The CinaVault Premium Windows release this build pairs to. The Windows
/// app sets the numbering; scripts/verify_project.py keeps this in step
/// with docs/platform-parity.json.
///
/// Pairing history: this was "v1.0.3 Pre-Beta Build 103", then paired to
/// Windows v2.1.7-beta-3. It now pairs to Windows v2.1.7-beta-7
/// (main commit 2991d7e8), the redesign release: "v2.1.7 Beta 7 Build 219"
/// is the published release name and tag, so the display name follows it
/// exactly.
///
/// This is NOT the iOS bundle identity: the iOS app itself remains
/// 1.0.3 (1003) in project.yml, a simulator-only unsigned test build.
/// Only the Windows reference it pairs to moves.
enum CinaVaultRelease {
    static let displayName = "v2.1.7 Beta 7 Build 219"

    /// Marketing version and build number from the app bundle, e.g. "1.0.3 (1003)".
    static var bundleVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
