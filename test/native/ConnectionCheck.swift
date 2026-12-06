import Foundation

@MainActor func checkConnection(url: URL, power: URL) async throws {
  let suite = "OtohaConnectionCheck." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let device = try await ReceiverNetwork.describe(url)
  // Hold the privacy decision independently of the discovery window.
  let (pending, decision) = AsyncStream<Void>.makeStream()
  var searchesBeforeLink = 0
  let setup = Remote(defaults: defaults, discover: { searchesBeforeLink += 1; return [device] })
  func waitForSetup() async {
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while !setup.busy {
      precondition(ContinuousClock.now < deadline, "Setup finished before the Local Network decision")
      await Task.yield()
    }
  }
  let firstSearch = Task {
    try await setup.locateDevices {
      for await _ in pending {}
    }
  }
  await waitForSetup()
  setup.networkPathChanged()
  precondition(searchesBeforeLink == 0, "Setup scanned while Local Network access was pending")
  decision.finish()
  let found = try await firstSearch.value
  precondition(found == [device] && searchesBeforeLink == 1)

  do {
    _ = try await setup.locateDevices { throw LocalNetworkAccess.Denied() }
    preconditionFailure("Denial must reach the connection screen")
  } catch is LocalNetworkAccess.Denied {}
  precondition(!setup.busy && searchesBeforeLink == 1)
  let (unanswered, _) = AsyncStream<Void>.makeStream()
  let cancelled = Task { try await setup.locateDevices { for await _ in unanswered {} } }
  await waitForSetup()
  cancelled.cancel()
  do {
    _ = try await cancelled.value
    preconditionFailure("A cancelled permission check started a scan")
  } catch is CancellationError {}
  precondition(!setup.busy && searchesBeforeLink == 1)
  let retried = try await setup.locateDevices {}
  precondition(retried == [device] && searchesBeforeLink == 2)
  print("Pending, allowed, denied, cancelled and retried setup searches passed.")

  defaults.set(try JSONEncoder().encode([device]), forKey: Remote.devicesKey)
  var searches = 0
  let remote = Remote(defaults: defaults, discover: { searches += 1; return [] })
  let start = ContinuousClock.now
  remote.becameActive()
  await remote.refresh()
  precondition(remote.receiver?.online == true && searches == 0)
  print("Saved stereo ready in \(start.duration(to: .now)).")
  var drops = 0
  for _ in 0..<100 {
    remote.enteredBackground()
    remote.becameActive()
    if remote.receiver?.online != true { drops += 1 }
    await remote.refresh()
  }
  precondition(drops == 0, "Lost ready controls on \(drops) of 100 short background/foreground cycles")

  func setState(_ value: String) throws { try Data(value.utf8).write(to: power, options: .atomic) }

  // The saved address starts answering again while the wider network search is still running.
  try setState("miss-description")
  var searchesOnOpen = 0
  let delayedSearch = Remote(defaults: defaults, discover: {
    searchesOnOpen += 1
    try await Task.sleep(for: .seconds(30))
    return []
  })
  delayedSearch.becameActive()
  let reconnect = Task { await delayedSearch.pollWhileActive() }
  let deadlineOnOpen = ContinuousClock.now.advanced(by: .seconds(6))
  while delayedSearch.receiver?.online != true, ContinuousClock.now < deadlineOnOpen {
    try await Task.sleep(for: .milliseconds(25))
  }
  reconnect.cancel()
  await reconnect.value
  precondition(searchesOnOpen == 1 && delayedSearch.receiver?.online == true,
               "A pending search kept an awake saved stereo disconnected")

  let missedHeartbeat = Remote(defaults: defaults, discover: { [] })
  missedHeartbeat.becameActive()
  try setState("miss-once")
  await missedHeartbeat.refresh()
  precondition(missedHeartbeat.receiver?.online == true, "One lost startup heartbeat offered Power On for an awake stereo")

  for resume in [false, true] {
    if resume {
      remote.enteredBackground()
      remote.becameActive()
    }
    try setState("miss-once")
    await remote.refresh()
    precondition(remote.receiver?.online == true, "One lost heartbeat disabled the remote")
  }

  // SwiftUI cancels its check on .inactive. If .active arrives while its TCP read is
  // pending, the replacement must be able to connect on its first poll.
  let opening = Remote(defaults: defaults, discover: { [] })
  let started = power.deletingPathExtension().appendingPathExtension("probe")
  try setState("late")
  let obsolete = Task { await opening.refresh() }
  let deadline = ContinuousClock.now.advanced(by: .seconds(3))
  while !FileManager.default.fileExists(atPath: started.path) {
    precondition(ContinuousClock.now < deadline, "Cold launch never reached the control port")
    try await Task.sleep(for: .milliseconds(10))
  }
  obsolete.cancel()
  try setState("on")
  await opening.refresh()
  precondition(opening.receiver?.online == true, "An old poll blocked activation until the next polling interval")
  await obsolete.value
  precondition(opening.receiver?.online == true)

  let pause = ContinuousClock.now
  remote.enteredBackground(at: pause)
  remote.becameActive(at: pause.advanced(by: .seconds(14 * 60)))
  precondition(remote.receiver?.online == true)
  remote.enteredBackground(at: pause)
  remote.becameActive(at: pause.advanced(by: .seconds(15 * 60)))
  precondition(remote.receiver?.connection == .connecting, "A long absence must expire the previous link")
  await remote.refresh()
  precondition(remote.receiver?.online == true && searches == 0)

  remote.enteredBackground()
  try setState("other")
  remote.becameActive()
  let sent = await remote.send("louder")
  precondition(!sent && remote.receiver?.connection == .offline, "A new stereo at the saved IP received a command")
  try setState("on")
  await remote.refresh()
  precondition(remote.receiver?.online == true)
  remote.networkPathChanged(available: false)
  precondition(remote.receiver?.connection == .offline)
  remote.networkPathChanged()
  await remote.refresh()
  precondition(remote.receiver?.online == true)

  let renderer = try await ReceiverNetwork.describe(url.deletingLastPathComponent().appendingPathComponent("renderer.xml"))
  precondition(renderer.renderer != nil)
  try setState("silent")
  let silentStart = ContinuousClock.now
  let reachable = await ReceiverNetwork.online(renderer)
  let fallbackTime = silentStart.duration(to: .now)
  precondition(reachable && fallbackTime < .seconds(1.3), "Silent TCP and working renderer took \(fallbackTime)")
  try setState("late")
  let late = await ReceiverNetwork.online(renderer)
  precondition(late, "Keep the full heartbeat window when the renderer is unavailable")
  try setState("multiple-frames")
  let afterSourceUpdate = await ReceiverNetwork.online(renderer)
  precondition(afterSourceUpdate, "An earlier source update hid the stereo's heartbeat")
  try setState("booting")
  let booting = await ReceiverNetwork.online(renderer)
  precondition(!booting, "TCP acceptance alone is insufficient")
  try setState("on")
  print("100 short returns, inactivity expiry, dropped probes and changed targets passed. Silent receiver ready in \(fallbackTime).")
}
