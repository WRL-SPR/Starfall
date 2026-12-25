import Foundation
import Testing
@testable import FreefallApp

@Test func settingsDeletedByAnAppCleanerComeBack() throws {
    let domain = "ai.freefall.app.settings-copy-tests"
    let store = try #require(UserDefaults(suiteName: domain))
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("settings-\(UUID().uuidString)/settings.plist")
    defer {
        store.removePersistentDomain(forName: domain)
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
    store.removePersistentDomain(forName: domain)

    // Setup not finished: nothing is copied, and there is nothing to restore.
    store.set("Local", forKey: "provider")
    SettingsCopy.save(store, domain: domain, to: file)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(!SettingsCopy.restore(store, domain: domain, from: file))

    store.set(true, forKey: "onboarded")
    store.set(true, forKey: "starfall.claudeWidget")
    SettingsCopy.save(store, domain: domain, to: file)
    let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)

    // Present settings are left alone.
    store.set("Demo", forKey: "provider")
    #expect(!SettingsCopy.restore(store, domain: domain, from: file))
    #expect(store.string(forKey: "provider") == "Demo")

    store.removePersistentDomain(forName: domain)
    #expect(SettingsCopy.restore(store, domain: domain, from: file))
    #expect(store.bool(forKey: "onboarded") && store.bool(forKey: "starfall.claudeWidget"))
    #expect(store.string(forKey: "provider") == "Local")
}
