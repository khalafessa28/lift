import Foundation

/// A workout finished on the watch, on its way to the phone (SPEC phase 2W #5). The id stays the same on
/// every retry, so the phone stores it once however many times it arrives.
struct WatchWorkoutPayload: Codable, Equatable, Sendable {
    static let currentVersion = 1
    /// The user-info key it travels under.
    static let userInfoKey = "workout"

    var version: Int = currentVersion
    var id: UUID
    var workout: LoggedWorkout
    /// The `HKWorkout` the watch saved, so the phone doesn't save it again.
    var healthWorkoutId: String?

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) -> WatchWorkoutPayload? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let payload = try? decoder.decode(WatchWorkoutPayload.self, from: data),
              payload.version == currentVersion, payload.workout.endedAt != nil else { return nil }
        return payload
    }
}
