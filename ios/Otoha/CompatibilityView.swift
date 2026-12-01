import SwiftUI

private struct DeviceDirectory: Decodable {
  struct Family: Decodable, Identifiable {
    var id: String { name }
    let name, category, controls: String
  }
  struct Group: Decodable {
    let brand, family, evidence, note, source: String
    let models: [String]
  }
  let families: [Family]
  let groups: [Group]
  static let bundled: Self? = {
    guard let url = Bundle.main.url(forResource: "supported-devices", withExtension: "json"),
          let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }()

  struct Match: Identifiable {
    let model: String
    let group: Group
    var id: String { group.family + "|" + group.brand + "|" + model }
  }

  func matches(_ query: String, family: Family) -> [Match] {
    func normalized(_ text: String) -> String {
      text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        .filter { $0.isLetter || $0.isNumber }
    }
    let terms = query.split(whereSeparator: \.isWhitespace).map { normalized(String($0)) }.filter { !$0.isEmpty }
    var result: [Match] = []
    for group in groups where group.family == family.name {
      for model in group.models {
        let text = normalized(group.brand + " " + model + " " + family.name)
        if terms.allSatisfy({ text.contains($0) }) { result.append(Match(model: model, group: group)) }
      }
    }
    return result.sorted { ($0.group.brand, $0.model) < ($1.group.brand, $1.model) }
  }
}

struct CompatibilityView: View {
  @State private var query = ""

  var body: some View {
    List {
      if let directory = DeviceDirectory.bundled {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          ForEach(["Audio", "Infrared"], id: \.self) { category in
            Section(category == "Audio" ? "Stereos and music players" : "Infrared blasters") {
              ForEach(directory.families.filter { $0.category == category }) { family in
                NavigationLink(family.name) {
                  List {
                    Section { Text(family.controls) }
                    results(directory.matches("", family: family), family)
                  }.navigationTitle(family.name)
                }
              }
            }
          }
        } else {
          let groups = directory.families.map { ($0, directory.matches(query, family: $0)) }.filter { !$0.1.isEmpty }
          if groups.isEmpty {
            ContentUnavailableView("No listed model matches", systemImage: "magnifyingglass",
              description: Text("A network player can still qualify through its local API. A stereo with an infrared handset may work with a learning blaster."))
          }
          ForEach(groups, id: \.0.id) { family, matches in
            Section(family.name) { results(matches, family) }
          }
        }
      } else {
        Text("The supported-device directory could not be opened.")
      }
    }
    .navigationTitle("Supported devices")
    .toolbar(.visible, for: .navigationBar)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Brand, model or protocol")
  }

  private func results(_ matches: [DeviceDirectory.Match], _ family: DeviceDirectory.Family) -> some View {
    ForEach(matches) { match in
      NavigationLink {
        List {
          let label = HardwareArt.label(brand: match.group.brand, model: match.model)
          if let asset = HardwareArt.asset(label) {
            Section {
              ProductModelPreview(label: label, asset: asset)
            } footer: {
              Text(asset == "AnybrandLearnedRemote" ? "Example handset. The appearance depends on your stereo."
                : asset == "TasmotaIR" ? "Example transmitter. The board and case depend on your installation."
                : "Enclosure illustration. Finishes and panel details can vary.")
            }
          }
          Section(match.group.brand) { Text(match.model).font(.headline); Text(family.controls) }
          if !match.group.note.isEmpty { Section("Setup") { Text(match.group.note) } }
          Section("Compatibility evidence") {
            Text(match.group.evidence)
            if let url = URL(string: match.group.source), url.scheme == "https" {
              Link("View source", destination: url)
            }
          }
        }.navigationTitle(match.model).navigationBarTitleDisplayMode(.inline)
      } label: {
        VStack(alignment: .leading) {
          Text(match.model)
          Text(match.group.brand).font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }
}
