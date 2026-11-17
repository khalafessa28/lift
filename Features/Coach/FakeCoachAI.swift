#if DEBUG
import Foundation

/// A canned coach for checking the chat UI in the simulator without an API key or network
/// (launch argument `-fakeCoach`). Debug builds only.
struct FakeCoachAI: CoachAI {
    var model: AIModel = .opus

    func reply(to text: String, history: [CoachMessage], context: CoachContext) async throws -> CoachReply {
        try await Task.sleep(for: .seconds(1))
        let arabic = context.languageCode.hasPrefix("ar")
        if history.isEmpty {
            return CoachReply(answer: CoachAnswer(
                message: arabic ? "كم يوماً في الأسبوع يمكن التمرين، وهل التفضيل للصالة أم الحصص أم الاثنين؟"
                                : "How many days a week can you train, and do you prefer the gym, classes or both?",
                exerciseIds: [], plan: nil, profile: nil))
        }
        let items: [AIPlan.Item] = [
            .init(exerciseId: "Barbell_Squat", sets: 3, repsMin: 8, reps: 12, restSeconds: 120, note: ""),
            .init(exerciseId: "Dumbbell_Bench_Press", sets: 3, repsMin: 8, reps: 12, restSeconds: 120, note: ""),
            .init(exerciseId: "Wide-Grip_Lat_Pulldown", sets: 3, repsMin: 8, reps: 12, restSeconds: 120, note: ""),
        ]
        let plan = AIPlan(name: arabic ? "الصالة + سبينينغ" : "Gym + spinning",
                          rationale: arabic ? "يوما قوة ويوم حصة بينهما." : "Two strength days with a class between them.",
                          days: [
                            .init(weekday: 1, kind: "gym", title: arabic ? "الجسم كامل أ" : "Full body A", classId: nil,
                                  cardioMinutes: nil, items: items),
                            .init(weekday: 3, kind: "class", title: "", classId: "spinning", cardioMinutes: nil, items: []),
                            .init(weekday: 5, kind: "gym", title: arabic ? "الجسم كامل ب" : "Full body B", classId: nil,
                                  cardioMinutes: nil, items: items),
                          ])
        return CoachReply(answer: CoachAnswer(
            message: arabic ? "هذه خطة من ثلاثة أيام: يوما قوة بالجسم كامل وحصة سبينينغ بينهما."
                            : "Here is a three-day plan: two full-body strength days with a spinning class between them.",
            exerciseIds: ["Barbell_Squat", "Wide-Grip_Lat_Pulldown"], plan: plan,
            profile: .init(daysPerWeek: 3, preferredWeekdays: [1, 3, 5], modality: "mixed", experience: "new",
                           sessionMinutes: 60, limitations: "")))
    }
}
#endif
