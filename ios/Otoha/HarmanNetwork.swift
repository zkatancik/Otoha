import Foundation

private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

enum LocalHTTP {
  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.allowsCellularAccess = false
    config.httpCookieStorage = nil
    config.urlCache = nil
    config.httpShouldSetCookies = false
    config.timeoutIntervalForRequest = 2
    config.timeoutIntervalForResource = 3
    return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }()

  static func allowed(_ url: URL, host: String) -> Bool {
    url.scheme == "http" && url.host == host && url.user == nil && url.password == nil &&
      HomeInterface.all.contains { $0.contains(host) }
  }

  static func fetch(_ request: URLRequest, limit: Int = 65536, emptyOnNotFound: Bool = false) async throws -> Data {
    guard let url = request.url, let host = url.host, allowed(url, host: host) else {
      throw RemoteError("Reconnect to your home Wi-Fi.")
    }
    let (stream, response) = try await session.bytes(for: request)
    if emptyOnNotFound, (response as? HTTPURLResponse)?.statusCode == 404 { return Data() }
    guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
      throw RemoteError("The device declined the request.", diagnosticCode: "http.rejected")
    }
    var data = Data()
    for try await byte in stream {
      guard data.count < limit else { throw RemoteError("The device sent an unexpected response.", diagnosticCode: "http.oversized") }
      data.append(byte)
    }
    return data
  }
}

private final class DeviceDescription: NSObject, XMLParserDelegate {
  var fields: [String: String] = [:]
  var rendererPath: String?
  var yamahaBase: URL?
  private var stack: [String] = []
  private var content = ""
  private var service: [String: String] = [:]
  func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
              qualifiedName qName: String?, attributes attributeDict: [String: String]) {
    stack.append(elementName)
    content = ""
    if elementName == "service" { service = [:] }
  }
  func parser(_ parser: XMLParser, foundCharacters string: String) { content += string }
  func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
    let value = content.trimmingCharacters(in: .whitespacesAndNewlines)
    if elementName == "X_URLBase" { yamahaBase = URL(string: value) }
    if stack.count == 3 && stack.dropLast().last == "device" { fields[elementName] = value }
    if stack.dropLast().last == "service" { service[elementName] = value }
    if elementName == "service", service["serviceType"] == "urn:schemas-upnp-org:service:RenderingControl:1" {
      rendererPath = service["controlURL"]
    }
    _ = stack.popLast()
    content = ""
  }
}

enum ReceiverNetwork {
  static func describe(_ url: URL) async throws -> ReceiverDevice {
    guard let first = try await describedDevices(url).first else { throw RemoteError("Unrecognized stereo.") }
    return first
  }

  private static func describedDevices(_ url: URL) async throws -> [ReceiverDevice] {
    let data = try await LocalHTTP.fetch(URLRequest(url: url))
    let parser = XMLParser(data: data)
    let xml = DeviceDescription()
    parser.shouldProcessNamespaces = true
    parser.shouldResolveExternalEntities = false
    parser.delegate = xml
    guard parser.parse(), let host = url.host else { throw RemoteError("Unrecognized stereo.") }
    let label = xml.fields["friendlyName"] ?? ""
    let maker = xml.fields["manufacturer"] ?? ""
    let avrManufacturer = ["denon", "denon professional", "marantz", "d&m holdings inc.", "d+m group"].contains(maker.lowercased())
    switch maker.lowercased() {
    case "bose", "bose corporation":
      if let device = try? await probe(.soundTouch, host: host, name: label, ports: [8090]) { return [device] }
    case "yamaha", "yamaha corporation":
      let base = xml.yamahaBase.flatMap { LocalHTTP.allowed($0, host: host) ? $0 : nil }
      if let device = try? await probe(.musicCast, host: host, name: label, ports: [base?.port ?? 80, 80]) { return [device] }
    case _ where avrManufacturer:
      let page = xml.fields["presentationURL"].flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
      let port = page.flatMap { LocalHTTP.allowed($0, host: host) ? $0.port : nil }
      if let device = try? await probe(.denon, host: host, name: label, ports: [port].compactMap { $0 } + NetworkAudioAPI.denon.defaultPorts) { return [device] }
    default: break
    }
    if avrManufacturer || xml.fields["deviceType"]?.lowercased().contains("schemas-denon-com:device:") == true ||
       xml.fields["modelDescription"]?.lowercased().contains("heos") == true {
      if let players = try? await HEOSPlayer.players(host: host, port: 1255, serial: xml.fields["serialNumber"]), !players.isEmpty { return players }
    }
    guard maker.range(of: #"^harman[\s/.-]*kardon(?:\s+international(?: industries)?(?:,? inc\.?)?)?$"#,
                      options: [.regularExpression, .caseInsensitive]) != nil,
          let id = xml.fields["UDN"], !id.isEmpty, id.count <= 200 else { return [try await UPnPPlayer.identify(url, bytes: data)] }
    let modelName = xml.fields["modelName"] ?? ""
    let name = modelName.isEmpty || modelName.lowercased() == "none" ? label : modelName
    guard let model = HarmanCatalog.shared.model(name) else { return [try await UPnPPlayer.identify(url, bytes: data)] }
    let renderer = xml.rendererPath.flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
    return [ReceiverDevice(id: id, host: host, model: model.model, name: label.isEmpty ? model.model : String(label.prefix(96)),
                    profile: model.profile, descriptionURL: url,
                    renderer: renderer.flatMap { LocalHTTP.allowed($0, host: host) && $0.port == url.port ? $0 : nil })]
  }

  private static func probe(_ api: NetworkAudioAPI, host: String, name: String = "", ports: [Int]) async throws -> ReceiverDevice {
    var checked = Set<Int>()
    for port in ports where checked.insert(port).inserted {
      try Task.checkCancellation()
      guard let url = URL(string: "http://\(host):\(port)" + api.identityPath) else { continue }
      if let device = try? await api.identify(at: url, name: name) { return device }
    }
    throw RemoteError("No compatible stereo answered at this address.")
  }

  static func find(at address: String) async throws -> [ReceiverDevice] {
    let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
    if input.hasPrefix("http://"), let url = URL(string: input), let host = url.host, LocalHTTP.allowed(url, host: host) {
      return try await describedDevices(url)
    }
    let parts = input.components(separatedBy: ":")
    let host = parts[0]
    let port = parts.count == 2 ? UInt16(parts[1]) : nil
    guard parts.count == 1 || (parts.count == 2 && (port ?? 0) > 0),
          HomeInterface.all.contains(where: { $0.contains(host) }) else {
      throw RemoteError("Enter the address shown in your stereo’s network settings, such as 192.168.1.20.")
    }
    if port == 1255, let players = try? await HEOSPlayer.players(host: host, port: 1255), !players.isEmpty { return players }
    if port == 60128, let device = try? await ISCPReceiver.identify(host: host, port: 60128) { return [device] }
    for api in [NetworkAudioAPI.musicCast, .denon, .bluos, .soundTouch] {
      try Task.checkCancellation()
      if let device = try? await probe(api, host: host, ports: port.map { [Int($0)] } ?? api.defaultPorts) { return [device] }
    }
    for (path, defaultPort) in [("dd.xml", 8080), ("description.xml", 8080), ("xml/device_description.xml", 1400)] {
      try Task.checkCancellation()
      if let url = URL(string: "http://\(host):\(port.map(Int.init) ?? defaultPort)/\(path)"), let devices = try? await describedDevices(url), !devices.isEmpty { return devices }
    }
    try Task.checkCancellation()
    if port != 1255, let players = try? await HEOSPlayer.players(host: host, port: port ?? 1255), !players.isEmpty { return players }
    if port != 60128, let device = try? await ISCPReceiver.identify(host: host, port: port ?? 60128) { return [device] }
    return []
  }

  static func identifyAtSavedAddress(_ saved: ReceiverDevice) async -> ReceiverDevice? {
    guard let url = saved.descriptionURL, url.host == saved.host, HomeInterface.all.contains(where: { $0.contains(saved.host) }) else { return nil }
    let device: ReceiverDevice?
    if let api = NetworkAudioAPI(rawValue: saved.profile) {
      device = try? await api.identify(at: url, name: saved.name)
    } else {
      device = try? await describe(url)
    }
    guard let device, device.id == saved.id, device.model == saved.model, device.profile == saved.profile else { return nil }
    return device
  }

  static func advertisement(_ packet: Datagram) -> (URL, ReceiverDevice?)? {
    let lines = String(decoding: packet.bytes, as: UTF8.self).components(separatedBy: .newlines)
    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      let parts = line.split(separator: ":", maxSplits: 1)
      if parts.count == 2 { headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces) }
    }
    let first = lines.first?.uppercased() ?? ""
    guard first.hasPrefix("HTTP/1.1 200") || first.hasPrefix("HTTP/1.0 200") ||
            (first.hasPrefix("NOTIFY * HTTP/1.1") && headers["nts"]?.lowercased() == "ssdp:alive"),
          let url = headers["location"].flatMap(URL.init(string:)), LocalHTTP.allowed(url, host: packet.host) else { return nil }
    let server = headers["server"] ?? ""
    guard let raw = server.captures(#"^Harman Kardon (BDS (?:G3|235|535|280S?|580S?))(?=\s|/|$)"#)?[1],
          let id = headers["usn"]?.components(separatedBy: "::").first, id.hasPrefix("uuid:"), id.count <= 200 else { return (url, nil) }
    let sModel = ["BDS 280", "BDS 580"].contains(raw.uppercased()) && server.lowercased().contains("/80s")
    guard let model = HarmanCatalog.shared.model(raw + (sModel ? "S" : "")) else { return (url, nil) }
    return (url, ReceiverDevice(id: id, host: packet.host, model: model.model, name: model.model, profile: model.profile, advertised: true))
  }

  static func discover() async throws -> [ReceiverDevice] {
    async let bluos = BluOSPlayer.discover()
    async let iscp = ISCPReceiver.discover()
    async let bose = discoverSoundTouch()
    var devices: [ReceiverDevice] = []
    var ssdpError: Error?
    do { devices = try await discoverSSDP() } catch { ssdpError = error }
    devices += (try? await bluos) ?? []
    devices += (try? await iscp) ?? []
    devices += (try? await bose) ?? []
    try Task.checkCancellation()
    if devices.isEmpty, let ssdpError { throw ssdpError }
    return preferredDevices(devices)
  }

  private static func discoverSoundTouch() async throws -> [ReceiverDevice] {
    let urls = try await LANServiceBrowser().search(types: ["_soundtouch._tcp."], path: "/info")
    return await withTaskGroup(of: ReceiverDevice?.self) { group in
      for url in urls { group.addTask { try? await SoundTouchPlayer.identify(url) } }
      var devices: [ReceiverDevice] = []
      for await device in group { if let device { devices.append(device) } }
      return devices
    }
  }

  private static func discoverSSDP() async throws -> [ReceiverDevice] {
    let targets = ["ssdp:all", "harman-com:service:remote-controller:1", "urn:schemas-upnp-org:device:MediaRenderer:1", "urn:schemas-denon-com:device:ACT-Denon:1", "urn:av-openhome-org:service:Product:1",
                   "upnp:rootdevice", "\"upnp:rootdevice\"", "upnp:all"]
    @Sendable func query(_ target: String, host: String) -> Data {
      Data("M-SEARCH * HTTP/1.1\r\nHOST: \(host):1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: \(target)\r\n\r\n".utf8)
    }
    let packets = try await localNetworkTask {
      if LocalDiscovery.usesAnnouncements {
        let messages = targets.map { query($0, host: "239.255.255.250") }
        return try LocalDiscovery.collect(group: "239.255.255.250", port: 1900) { _, _ in messages }
      }
      return try LocalDiscovery.addressed(port: 1900) { _, _, host in
        [query("ssdp:all", host: host), query("upnp:rootdevice", host: host), query("harman-com:service:remote-controller:1", host: host)]
      }
    }
    try Task.checkCancellation()
    let entries = packets.compactMap(advertisement)
    var devices = entries.compactMap(\.1)
    var urls = Set(entries.filter { $0.1 == nil || $0.0.port != 10025 }.map(\.0)).prefix(64).makeIterator()
    await withTaskGroup(of: [ReceiverDevice].self) { group in
      for _ in 0..<8 {
        if let url = urls.next() { group.addTask { (try? await describedDevices(url)) ?? [] } }
      }
      for await players in group {
        devices += players
        if let url = urls.next() { group.addTask { (try? await describedDevices(url)) ?? [] } }
      }
    }
    return devices
  }

  static func preferredDevices(_ devices: [ReceiverDevice]) -> [ReceiverDevice] {
    let nativeHosts = Set(devices.filter { $0.profile != "upnp" }.map(\.host))
    var ids = Set<String>(), harmanHosts = Set<String>()
    func quality(_ device: ReceiverDevice) -> Int { device.renderer != nil ? 2 : (device.advertised == true ? 0 : 1) }
    return devices.sorted { quality($0) > quality($1) }.filter { device in
      if device.profile == "upnp" && nativeHosts.contains(device.host) { return false }
      if NetworkAudioAPI(rawValue: device.profile) == nil && !harmanHosts.insert(device.host).inserted { return false }
      return ids.insert(device.id).inserted
    }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
  }

  private static func write(_ packets: [Data], to device: ReceiverDevice) async throws -> (LocalSocket, TimeInterval) {
    guard HarmanCatalog.shared.profiles[device.profile] != nil else { throw RemoteError("Unsupported stereo.", diagnosticCode: "catalog.profileMissing") }
    return try await Task.detached {
      let end = LocalSocket.now + 1.7
      #if OTOHA_TEST_FIXTURES
      let port = ProcessInfo.processInfo.environment["OTOHA_FIXTURE_HARMAN_PORT"].flatMap(UInt16.init) ?? 10025
      #else
      let port: UInt16 = 10025
      #endif
      let socket = try LocalSocket.connect(to: device.host, port: port, until: end)
      for (index, data) in packets.enumerated() {
        if index > 0 { try await Task.sleep(for: .milliseconds(50)) }
        try socket.write(data, until: end)
      }
      return (socket, end)
    }.value
  }

  static func transmit(_ device: ReceiverDevice, packets: [Data]) async throws {
    _ = try await write(packets, to: device)
  }

  static func online(_ device: ReceiverDevice) async -> Bool {
    if let api = NetworkAudioAPI(rawValue: device.profile) { return await api.online(device) }
    guard let profile = HarmanCatalog.shared.profiles[device.profile],
          let (socket, end) = try? await write([profile.packet("heart-alive", zone: "")], to: device),
          !Task.isCancelled else { return false }
    @Sendable func heartbeat() async -> Data {
      await withTaskCancellationHandler {
        await Task.detached { socket.read(until: end, complete: profile.heartbeatReceived) }.value
      } onCancel: { socket.interruptRead() }
    }
    if ["stereo", "mm"].contains(device.profile), let renderer = device.renderer {
      // Normal replies get the socket to themselves. After brief silence, the HK 3770
      // can prove readiness through RenderingControl while a late heartbeat is still valid.
      let readable = await Task.detached { socket.ready(POLLIN, until: min(end, LocalSocket.now + 0.4)) }.value
      guard !Task.isCancelled else { return false }
      if readable {
        let reply = await heartbeat()
        if !reply.isEmpty { return profile.heartbeatReceived(reply) }
        return await rendererOnline(renderer)
      }
      return await withTaskGroup(of: Bool.self) { group in
        group.addTask { profile.heartbeatReceived(await heartbeat()) }
        group.addTask { await rendererOnline(renderer) }
        for await online in group where online {
          group.cancelAll()
          return true
        }
        return false
      }
    }
    let reply = await heartbeat()
    if profile.heartbeatReceived(reply) { return true }
    return reply.isEmpty && ["AVR 170", "AVR 1700", "AVR 170/1700", "AVR 170/230C"].contains(device.model)
  }

  private static func rendererOnline(_ url: URL) async -> Bool {
    let type = "urn:schemas-upnp-org:service:RenderingControl:1"
    for (action, field) in [("GetVolume", "CurrentVolume"), ("GetMute", "CurrentMute")] {
      guard !Task.isCancelled else { return false }
      var request = URLRequest(url: url)
      request.httpMethod = "POST"
      request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
      request.setValue("\"\(type)#\(action)\"", forHTTPHeaderField: "SOAPAction")
      request.httpBody = Data("<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><u:\(action) xmlns:u=\"\(type)\"><InstanceID>0</InstanceID><Channel>Master</Channel></u:\(action)></s:Body></s:Envelope>".utf8)
      if let bytes = try? await LocalHTTP.fetch(request) {
        let response = String(decoding: bytes, as: UTF8.self)
        if response.contains(action + "Response"), let value = Int(response.xmlValue(field)),
           (0...(action == "GetMute" ? 1 : 100)).contains(value) { return true }
      }
    }
    return false
  }
}
