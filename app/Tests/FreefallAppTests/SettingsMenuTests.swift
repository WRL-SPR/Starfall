import AppKit
import Testing
@testable import FreefallApp

/// Cmd+, opens Settings: the app menu carries it, as in every Mac app.
@MainActor @Test func theAppMenuOpensSettings() throws {
    _ = NSApplication.shared
    let before = NSApp.mainMenu
    defer { NSApp.mainMenu = before }
    let delegate = AppDelegate()
    delegate.installMenu()
    let items = NSApp.mainMenu?.items.first?.submenu?.items ?? []
    let settings = try #require(items.first { $0.keyEquivalent == "," })
    #expect(settings.keyEquivalentModifierMask == .command)
    #expect(settings.target === delegate && settings.action == #selector(AppDelegate.openSettingsWindow))
}
