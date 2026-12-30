import Foundation

enum AppVersion {
    static var current: String { value("CFBundleShortVersionString") }
    static var build: String { value("CFBundleVersion") }

    private static func value(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
}
