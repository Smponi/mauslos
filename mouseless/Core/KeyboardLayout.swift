//
//  KeyboardLayout.swift
//  mouseless
//
//  One keyboard layout's UCKeyboardLayout data: key labels and "what does this combination type?".
//

import Carbon.HIToolbox
import Combine
import Foundation

// MARK: - KeyboardLayout

/// Immutable snapshot of a layout. Injected into labels and binding warnings so tests can use German/US layouts
/// regardless of the machine's current input source.
struct KeyboardLayout {
    // MARK: - Lifecycle

    init?(inputSource: TISInputSource) {
        guard let rawData = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        data = Unmanaged<CFData>.fromOpaque(rawData).takeUnretainedValue()
        if let rawID = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceID) {
            identifier = Unmanaged<CFString>.fromOpaque(rawID).takeUnretainedValue() as String
        } else {
            identifier = "unknown"
        }
    }

    // MARK: - Internal

    enum Translation: Equatable {
        case character(String)
        case deadKey
        case nothing
    }

    let identifier: String

    /// The layout the user types with right now (also for input methods such as Kotoeri, which have no key data).
    static func current() -> KeyboardLayout? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else {
            return nil
        }
        return KeyboardLayout(inputSource: source)
    }

    /// An installed layout by input source ID, e.g. `com.apple.keylayout.German`. Enabled or not.
    static func installed(id: String) -> KeyboardLayout? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = list.first
        else {
            return nil
        }
        return KeyboardLayout(inputSource: source)
    }

    /// What pressing `keyCode` with `modifiers` produces in a text field of this layout. `forDisplay` resolves dead
    /// keys to their spacing accent (key caps) instead of reporting `.deadKey`.
    func translate(_ keyCode: UInt16, modifiers: [ModifierKey] = [], forDisplay: Bool = false) -> Translation {
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let modifierState = modifiers.reduce(UInt32(0)) { $0 | $1.carbonKeyState }
        let status = withLayout { layout in
            UCKeyTranslate(
                layout,
                keyCode,
                UInt16(forDisplay ? kUCKeyActionDisplay : kUCKeyActionDown),
                modifierState,
                UInt32(LMGetKbdType()),
                forDisplay ? OptionBits(kUCKeyTranslateNoDeadKeysBit) : 0,
                &deadKeyState,
                chars.count,
                &length,
                &chars
            )
        }
        guard status == noErr else {
            return .nothing
        }
        if length == 0 {
            return deadKeyState != 0 ? .deadKey : .nothing
        }
        let string = String(utf16CodeUnits: chars, count: length)
        guard let scalar = string.unicodeScalars.first, scalar.value >= 0x20, scalar.value != 0x7F else {
            return .nothing
        }
        return .character(string)
    }

    /// Upper-cased base character of a key, or nil when it types nothing visible (space, return, F-keys…).
    /// Cached per layout snapshot: Settings and the menu bar ask for the same few dozen keys on every render.
    func label(for keyCode: UInt16) -> String? {
        if let cached = labelCache.labels[keyCode] {
            return cached
        }
        let label = uncachedLabel(for: keyCode)
        labelCache.labels[keyCode] = .some(label)
        return label
    }

    // MARK: - Private

    /// Shared by copies of one snapshot; a new layout (input source switch) starts empty.
    private final class LabelCache {
        var labels: [UInt16: String?] = [:]
    }

    private let data: CFData
    private let labelCache = LabelCache()

    private func uncachedLabel(for keyCode: UInt16) -> String? {
        guard case let .character(string) = translate(keyCode, forDisplay: true),
              !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return string.uppercased()
    }

    private func withLayout(_ body: (UnsafePointer<UCKeyboardLayout>) -> OSStatus) -> OSStatus {
        guard let bytes = CFDataGetBytePtr(data) else {
            return OSStatus(paramErr)
        }
        return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1, body)
    }
}

extension ModifierKey {
    /// Carbon `EventModifiers >> 8`, the modifier state `UCKeyTranslate` expects.
    fileprivate var carbonKeyState: UInt32 {
        switch self {
        case .command: UInt32(cmdKey >> 8)
        case .shift: UInt32(shiftKey >> 8)
        case .option: UInt32(optionKey >> 8)
        case .control: UInt32(controlKey >> 8)
        }
    }
}

// MARK: - KeyboardLayoutMonitor

/// Caches the current layout and refreshes it when the user switches input sources, so every label in Settings,
/// menu bar and setup guide follows QWERTZ/AZERTY/… live.
@MainActor
final class KeyboardLayoutMonitor: ObservableObject {
    // MARK: - Lifecycle

    private init() {
        layout = KeyboardLayout.current()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    // MARK: - Internal

    static let shared = KeyboardLayoutMonitor()

    @Published private(set) var layout: KeyboardLayout?

    func refresh() {
        layout = KeyboardLayout.current()
        logInfo(.settings, "Keyboard layout changed")
    }

    // MARK: - Private

    private var observer: NSObjectProtocol?
}
