//
//  LocalizationHelper.swift
//  Textra
//
//  Runtime string lookup helpers for semantic dot-keys defined in Localizable.xcstrings.
//

import Foundation

/// Thread-safe helper resolving semantic dot-keys and formatted strings from `Localizable.xcstrings`.
public nonisolated enum L10n {
    public static func tr(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: "Localizable")
    }

    public static func fmt(_ key: String, _ arguments: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, locale: .current, arguments: arguments)
    }
}
