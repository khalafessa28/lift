import Foundation
import Testing
@testable import Lift

@Suite("Voice language — SPEC §14")
struct VoiceLanguageTests {
    @Test func chosenLanguagesListenForThemselves() {
        #expect(SpeechLanguage.arabic.resolved == .arabic)
        #expect(SpeechLanguage.english.resolved == .english)
        #expect(SpeechLanguage.arabic.locale.identifier == "ar-SA")
        #expect(SpeechLanguage.english.locale.identifier == "en-US")
        #expect(SpeechLanguage.automatic.resolved != .automatic)
    }

    @Test func profileKeepsTheChoiceApartFromTheAppLanguage() {
        let profile = UserProfile()
        #expect(profile.speechLanguage == .automatic)
        profile.speechLanguage = .arabic
        #expect(profile.speechLanguageRaw == "ar-SA")
        profile.speechLanguageRaw = "xx"
        #expect(profile.speechLanguage == .automatic)
    }
}
