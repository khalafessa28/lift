import Foundation
import Testing
@testable import Lift

@Suite("Formatting — signs stay with their numbers in Arabic")
struct FormattingTests {
    @Test func signedPercentKeepsSignAndPercentInOneRun() {
        let up = 3.94.signedPercent()
        #expect(up.hasPrefix("\u{2066}+"))
        #expect(up.hasSuffix("%\u{2069}") || up.hasSuffix("٪\u{2069}") || up.hasSuffix("\u{066A}\u{2069}"))
        #expect((-2.0).signedPercent().hasPrefix("\u{2066}−"))
        #expect(!0.0.signedPercent().contains("+") && !0.0.signedPercent().contains("−"))
    }
}
