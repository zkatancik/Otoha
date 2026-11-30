import Foundation

/// A user-taught infrared remote for a stereo without a network control interface.
struct IRHandset: Codable, Equatable {
  static let profile = "infrared"
  static let required = ["louder", "quieter", "mute"]
  static let optionalPower = ["wake", "standby"]
  let blaster: LocalBlaster
  let signals: [String: Data]

  static func supports(_ blaster: LocalBlaster) -> Bool {
    [.broadlink, .irkit, .remo].contains(blaster.kind)
  }

  var actions: [String] { (Self.required + Self.optionalPower).filter { signals[$0] != nil } }

  var valid: Bool {
    Self.supports(blaster) && !blaster.id.isEmpty && blaster.learnedOn == nil && blaster.learnedForModel == nil &&
      Self.required.allSatisfy { signals[$0] != nil } &&
      signals.allSatisfy { (Self.required + Self.optionalPower).contains($0.key) && DirectInfrared.validLearnedSignal($0.value, for: blaster.kind) }
  }

  func resolve() async throws -> LocalBlaster {
    guard valid else { throw RemoteError("Teach this infrared remote again.") }
    let current = try await DirectInfrared.resolve(blaster)
    guard current.id == blaster.id, current.kind == blaster.kind else { throw RemoteError("The linked blaster changed. Find it again.") }
    return current
  }

  func send(_ action: String, through current: LocalBlaster) async throws {
    guard current.id == blaster.id, current.kind == blaster.kind, let signal = signals[action],
          (Self.required + Self.optionalPower).contains(action) else { throw RemoteError("This infrared button is unavailable.") }
    try Task.checkCancellation()
    try await DirectInfrared.sendLearned(signal, through: current)
  }

  func device(named name: String) throws -> ReceiverDevice {
    let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard valid, !label.isEmpty, label.count <= 96 else { throw RemoteError("Name the stereo and teach its volume and mute buttons.") }
    return ReceiverDevice(id: "ir." + UUID().uuidString, host: blaster.host, model: "Infrared stereo",
                          name: label, profile: Self.profile, handset: self)
  }
}
