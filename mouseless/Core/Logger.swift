//
//  Logger.swift
//  mouseless
//
//  Structured logging with opt-in via Settings
//

import Foundation
import os.log

// MARK: - LogCategory

enum LogCategory: String, CaseIterable {
    case eventTap = "EventTap"
    case hintMode = "HintMode"
    case gridMode = "GridMode"
    case mouse = "Mouse"
    case accessibility = "Accessibility"
    case settings = "Settings"
    case scrollMode = "ScrollMode"
}

// MARK: - LogLevel

enum LogLevel: Int, Comparable, CaseIterable {
    case debug = 0
    case info = 1
    case warn = 2
    case error = 3

    // MARK: - Internal

    var label: String {
        switch self {
        case .debug: "Debug"
        case .info: "Info"
        case .warn: "Warning"
        case .error: "Error"
        }
    }

    static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Logger

final class Logger {
    // MARK: - Lifecycle

    private init() {
        subsystem = Bundle.main.bundleIdentifier ?? "com.mouseless"
    }

    // MARK: - Internal

    static let shared = Logger()

    var isEnabled: Bool {
        UserSettings.shared.loggingEnabled
    }

    var minimumLevel: LogLevel {
        LogLevel(rawValue: UserSettings.shared.loggingLevel) ?? .info
    }

    func log(_ level: LogLevel, category: LogCategory, _ message: @autoclosure () -> String) {
        guard isEnabled, level >= minimumLevel else {
            return
        }

        let logger = loggers[category] ?? {
            let log = OSLog(subsystem: subsystem, category: category.rawValue)
            loggers[category] = log
            return log
        }()

        let type: OSLogType =
            switch level {
            case .debug: .debug
            case .info: .info
            case .warn: .default
            case .error: .error
            }

        os_log("%{public}@", log: logger, type: type, message())
    }

    // MARK: - Private

    private let subsystem: String
    private var loggers: [LogCategory: OSLog] = [:]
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
