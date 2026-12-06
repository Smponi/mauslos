import Foundation

// MARK: - ChromiumRuntime

/// Decides from an app bundle whether its web content is rendered by Chromium (Electron, CEF, Chrome-family
/// browsers). The scanner uses the answer to skip AX work Chromium is known never to answer usefully
/// (docs/architecture/electron-accessibility.md § Chromium fast paths). No AX call, no process inspection.
nonisolated enum ChromiumRuntime {
    // MARK: - Internal

    /// Pure rule over the names in `Contents/Frameworks`.
    static func isChromiumBased(frameworkNames: [String]) -> Bool {
        frameworkNames.contains { name in
            embeddedRuntimes.contains(name) || browserFrameworks.contains(name)
        }
    }

    static func isChromiumBased(bundleURL: URL) -> Bool {
        let frameworks = bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: frameworks.path)) ?? []
        return isChromiumBased(frameworkNames: names)
    }

    // MARK: - Private

    private static let embeddedRuntimes: Set = [
        "Electron Framework.framework",
        "Chromium Embedded Framework.framework",
    ]

    private static let browserFrameworks: Set = [
        "Google Chrome Framework.framework",
        "Chromium Framework.framework",
        "Microsoft Edge Framework.framework",
        "Brave Browser Framework.framework",
        "Vivaldi Framework.framework",
        "Opera Framework.framework",
        "Arc Framework.framework",
    ]
}

// MARK: - ChromiumRuntimeCache

/// One directory listing per bundle path for the life of the process.
@MainActor
final class ChromiumRuntimeCache {
    // MARK: - Internal

    static let shared = ChromiumRuntimeCache()

    func isChromiumBased(bundleURL: URL?) -> Bool {
        guard let bundleURL else {
            return false
        }
        if let known = answers[bundleURL.path] {
            return known
        }
        let answer = ChromiumRuntime.isChromiumBased(bundleURL: bundleURL)
        answers[bundleURL.path] = answer
        return answer
    }

    // MARK: - Private

    private var answers: [String: Bool] = [:]
}
