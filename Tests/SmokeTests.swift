import Testing
@testable import Lift

@Suite("Smoke")
struct SmokeTests {
    @Test func appModuleLoads() {
        #expect(Bool(true))
    }
}
