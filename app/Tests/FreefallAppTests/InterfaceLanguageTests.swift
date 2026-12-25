import Testing
@testable import FreefallApp

struct InterfaceLanguageTests {
    @Test func selection() {
        #expect(InterfaceLanguage.system.resolved(["ko-KR"]) == "ko")
        #expect(InterfaceLanguage.system.resolved(["en-US"]) == "en")
        #expect(InterfaceLanguage.en.resolved(["ko-KR"]) == "en")
        #expect(InterfaceLanguage.ko.resolved(["en-US"]) == "ko")
        #expect(InterfaceLanguage.original["왼쪽 상단"] == "Top left")
    }
}
