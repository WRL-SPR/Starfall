import Foundation

/// A copy of the settings next to the ChatGPT sign-in. App cleaners delete the
/// preferences file along with an old copy of the app, and the next start then
/// looked like a first install. API keys are in the Keychain, never in here.
enum SettingsCopy {
    static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/starfall/settings.plist")
    }

    /// Puts the copy back when the settings are gone. Only a finished setup is
    /// ever copied; what is set already wins. True when something came back.
    @discardableResult
    static func restore(_ store: UserDefaults, domain: String, from file: URL = file) -> Bool {
        let now = store.persistentDomain(forName: domain) ?? [:]
        guard now["onboarded"] == nil, let data = try? Data(contentsOf: file),
              let saved = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              saved["onboarded"] as? Bool == true else { return false }
        store.setPersistentDomain(saved.merging(now) { _, set in set }, forName: domain)
        return true
    }

    static func save(_ store: UserDefaults, domain: String, to file: URL = file) {
        guard let now = store.persistentDomain(forName: domain), now["onboarded"] as? Bool == true,
              let data = try? PropertyListSerialization.data(fromPropertyList: now, format: .xml, options: 0),
              data != (try? Data(contentsOf: file)) else { return }
        let files = FileManager.default
        try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        guard (try? data.write(to: file, options: .atomic)) != nil else { return }
        try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
