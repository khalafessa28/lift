import Foundation
import Testing
@testable import Lift

@Suite("Supersets and drop sets — SPEC phase 2 #9")
struct SetFlowTests {
    @Test func restRules() {
        #expect(SetFlow.rest(after: .working, nextIsDrop: false, partnerFollows: false, plannedRest: 120) == 120)
        #expect(SetFlow.rest(after: .working, nextIsDrop: true, partnerFollows: false, plannedRest: 120) == 0)
        #expect(SetFlow.rest(after: .working, nextIsDrop: false, partnerFollows: true, plannedRest: 120) == 0)
        #expect(SetFlow.rest(after: .warmup, nextIsDrop: false, partnerFollows: false, plannedRest: 120) == 60)
        #expect(SetFlow.rest(after: .warmup, nextIsDrop: false, partnerFollows: false, plannedRest: 45) == 45)
        #expect(SetFlow.rest(after: .drop, nextIsDrop: false, partnerFollows: false, plannedRest: 90) == 90)
    }

    @Test func dropWeightIsEightyPercentSnappedDown() {
        #expect(SetFlow.dropWeight(after: 60) == 47.5)
        #expect(SetFlow.dropWeight(after: 25) == 20)
        #expect(SetFlow.dropWeight(after: 2.5) == nil)
        #expect(SetFlow.dropWeight(after: nil) == nil)
    }

    @Test func supersetLabelsAndPartners() {
        let groups: [Int?] = [nil, 3, 3, nil, 7, 7, 9]
        #expect(SetFlow.supersetLabels(groups) == [nil, "A", "A", nil, "B", "B", nil])
        #expect(SetFlow.partnerFollows(index: 1, groups: groups))
        #expect(!SetFlow.partnerFollows(index: 2, groups: groups))
        #expect(!SetFlow.partnerFollows(index: 6, groups: groups))
        #expect(!SetFlow.partnerFollows(index: 0, groups: groups))
    }
}
