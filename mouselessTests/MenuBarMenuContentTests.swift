@testable import mouseless
import XCTest

// MARK: - MenuBarMenuContentTests

/// The status item menu as values: one command per state, fixes next to their explanation, commands last.
final class MenuBarMenuContentTests: XCTestCase {
    // MARK: - Internal

    func testActiveMenuOffersPauseAndShortcuts() {
        let entries = entries(.running)

        XCTAssertEqual(entries.first, .header)
        XCTAssertEqual(
            entries[1],
            .command(title: String(localized: "Pause Mouseless"), command: .toggle)
        )
        XCTAssertTrue(entries.contains(.shortcuts))
        XCTAssertEqual(entries.compactMap(\.command), [.toggle, .openSettings, .showSetup, .quit])
    }

    func testPausedMenuOffersResume() {
        XCTAssertEqual(
            entries(.disabled)[1],
            .command(title: String(localized: "Resume Mouseless"), command: .toggle)
        )
    }

    func testTransitionShowsDisabledToggleNamedAfterTransition() {
        let entries = entries(.starting)

        XCTAssertEqual(
            entries[1],
            .command(title: String(localized: "Starting…"), command: .toggle, isEnabled: false)
        )
    }

    func testMissingAccessExplainsAndOffersGrantInsteadOfToggle() {
        let entries = entries(.disabled, needsPermission: true)

        guard case let .note(note) = entries[1] else {
            return XCTFail("note expected before the fix")
        }
        XCTAssertEqual(note.symbolName, "lock.shield")
        XCTAssertEqual(entries[2].command, .grantAccess)
        XCTAssertFalse(entries.contains { $0.command == .toggle })
        XCTAssertFalse(entries.contains(.shortcuts), "no shortcuts without access")
        XCTAssertTrue(entries.contains(
            .placeholder(String(localized: "Once access is granted, your shortcuts appear here."))
        ))
    }

    func testFailedPauseExplainsAndOffersRetry() {
        let entries = entries(.failed(.interactionReleaseFailed))

        guard case let .note(note) = entries[1] else {
            return XCTFail("note expected before the retry")
        }
        XCTAssertNil(note.title, "the header already says “Couldn’t Pause”")
        XCTAssertEqual(note.symbolName, "exclamationmark.triangle")
        XCTAssertEqual(entries[2].command, .retryPause)
        XCTAssertFalse(entries.contains { $0.command == .toggle })
    }

    func testActivationNoticeAddsAcknowledgeAndChange() {
        let entries = entries(.running, notice: .movedToRightOption)
        let commands = entries.compactMap(\.command)

        XCTAssertEqual(commands, [.toggle, .acknowledgeNotice, .changeActivation, .openSettings, .showSetup, .quit])
        XCTAssertTrue(entries.contains {
            if case let .note(note) = $0 {
                return note.symbolName == "keyboard.badge.ellipsis"
            }
            return false
        })
    }

    func testSettingsAndQuitCarryStandardKeyEquivalents() {
        let entries = entries(.running)

        XCTAssertTrue(entries.contains(
            .command(title: String(localized: "Settings…"), command: .openSettings, keyEquivalent: ",")
        ))
        XCTAssertEqual(
            entries.last,
            .command(title: String(localized: "Quit Mouseless"), command: .quit, keyEquivalent: "q")
        )
    }

    func testNoAdjacentOrTrailingSeparators() {
        let states: [(MouselessRuntimeState, Bool)] = [
            (.running, false), (.disabled, true), (.failed(.interactionReleaseFailed), false), (.stopping, false),
        ]
        for (state, permission) in states {
            for notice in [nil, ActivationChangeNotice.exactMatching] {
                let entries = entries(state, needsPermission: permission, notice: notice)
                XCTAssertNotEqual(entries.last, .separator)
                for (lhs, rhs) in zip(entries, entries.dropFirst()) {
                    XCTAssertFalse(lhs == .separator && rhs == .separator, "double separator in \(state)")
                }
            }
        }
    }

    // MARK: - Private

    private func entries(
        _ state: MouselessRuntimeState,
        needsPermission: Bool = false,
        notice: ActivationChangeNotice? = nil
    )
        -> [MenuBarMenuEntry] {
        MenuBarMenuEntry.entries(
            status: MenuBarStatus(runtimeState: state, needsPermission: needsPermission),
            notice: notice,
            activation: .default
        )
    }
}
