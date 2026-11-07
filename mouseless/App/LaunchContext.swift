//
//  LaunchContext.swift
//  mouseless
//
//  Why this process was launched. Decided once, before any app state exists (ADR 0010).
//

import Foundation

// MARK: - LaunchContext

nonisolated enum LaunchContext: Equatable {
    /// A user launched Mouseless: menu bar, runtime, event tap, setup guide, the real defaults domain.
    case application
    /// XCTest launched the bundle as `TEST_HOST`: no runtime, no windows, a private defaults suite.
    case testHost

    // MARK: - Lifecycle

    /// Hosted tests always carry the injected bundle's path (Xcode and `xcodebuild`, every configuration).
    /// `XCTestConfigurationFilePath` is not used: current Xcode sets it, but empty.
    init(environment: [String: String]) {
        self = environment["XCTestBundlePath"] != nil ? .testHost : .application
    }

    // MARK: - Internal

    static let current = LaunchContext(environment: ProcessInfo.processInfo.environment)
}

// MARK: - Defaults store

extension UserDefaults {
    /// The one store for Mouseless's own settings. The app uses its domain `com.phil.mouseless`; a test host uses
    /// `testHostSuiteName(for:)`, emptied at launch, so test runs never read or write a user's real settings.
    /// SwiftLint (`mouseless_defaults_store`) rejects the standard store and `@AppStorage` without `store:` in app
    /// code.
    nonisolated static let mouseless: UserDefaults = {
        switch LaunchContext.current {
        case .application:
            return .standard
        case .testHost:
            let name = testHostSuiteName(for: Bundle.main.bundlePath)
            UserDefaults().removePersistentDomain(forName: name)
            // Never nil for this name (only the global domain or the app's own id are rejected);
            // `TestHostIsolationTests` fails if this ever resolves to `.standard`.
            return UserDefaults(suiteName: name) ?? .standard
        }
    }()

    /// One suite per built test host (DerivedData path): concurrent runs from different checkouts never share it, and
    /// repeated runs reuse one file instead of leaving a new one behind each time.
    nonisolated static func testHostSuiteName(for bundlePath: String) -> String {
        // FNV-1a: stable across processes, unlike `Hasher`.
        let hash = bundlePath.utf8.reduce(UInt64(0xCB_F2_9C_E4_84_22_23_25)) { ($0 ^ UInt64($1)) &* 0x1_00_00_00_01_B3 }
        return "com.phil.mouseless.testhost.\(String(hash, radix: 36))"
    }
}
