//
//  SettingsProviding.swift
//  mouseless
//
//  Protocol for settings abstraction
//

import Foundation

protocol SettingsProviding: AnyObject {
    var cursorSpeed: Double { get }
    var selectedModifier: ModifierKey { get }
    var hintCharacters: String { get }
    var hintScanningDepth: Int { get }
    var gridRightClickModifier: ModifierKey { get }
    var keyMapping: [UInt16: MouseAction] { get }
    var loggingEnabled: Bool { get }
    var loggingLevel: Int { get }
    func action(for keyCode: UInt16) -> MouseAction?
}
