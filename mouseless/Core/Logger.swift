//
//  Logger.swift
//  mouseless
//
//  Structured logging with opt-in via Settings
//

import os.log
import Foundation

enum LogCategory: String, CaseIterable {
    case eventTap = "EventTap"
    case hintMode = "HintMode"
    case gridMode = "GridMode"
    case mouse = "Mouse"
    case accessibility = "Accessibility"
    case settings = "Settings"
}

enum LogLevel: Int, Comparable, CaseIterable {
    case debug = 0
    case info = 1
    case warn = 2
    case error = 3

    static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var label: String {
        switch self {
        case .debug: return "Debug"
        case .info: return "Info"
        case .warn: return "Warning"
        case .error: return "Error"
        }
    }
}

final class Logger {
    static let shared = Logger()

    private let subsystem: String
    private var loggers: [LogCategory: OSLog] = [:]

    private init() {
        self.subsystem = Bundle.main.bundleIdentifier ?? "com.mouseless"
    }

    var isEnabled: Bool {
        UserSettings.shared.loggingEnabled
    }

    var minimumLevel: LogLevel {
        LogLevel(rawValue: UserSettings.shared.loggingLevel) ?? .info
    }

    func log(_ level: LogLevel, category: LogCategory, _ message: @autoclosure () -> String) {
        guard isEnabled, level >= minimumLevel else { return }

        let logger = loggers[category] ?? {
            let log = OSLog(subsystem: subsystem, category: category.rawValue)
            loggers[category] = log
            return log
        }()

        let type: OSLogType
        switch level {
        case .debug: type = .debug
        case .info: type = .info
        case .warn: type = .default
        case .error: type = .error
        }

        os_log("%{public}@", log: logger, type: type, message())
    }
}

// MARK: - Convenience Functions

func logDebug(_ category: LogCategory, _ msg: @autoclosure () -> String) {
    Logger.shared.log(.debug, category: category, msg())
}

func logInfo(_ category: LogCategory, _ msg: @autoclosure () -> String) {
    Logger.shared.log(.info, category: category, msg())
}

func logWarn(_ category: LogCategory, _ msg: @autoclosure () -> String) {
    Logger.shared.log(.warn, category: category, msg())
}

func logError(_ category: LogCategory, _ msg: @autoclosure () -> String) {
    Logger.shared.log(.error, category: category, msg())
}
