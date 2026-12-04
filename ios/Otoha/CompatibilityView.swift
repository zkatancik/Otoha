import GoogleMobileAds
import SwiftUI

private struct DeviceDirectory: Decodable {
  struct Family: Decodable, Identifiable {
    var id: String { name }
    let name, displayName, category, controls: String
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
    var displayName: String { group.family == "Learned infrared" ? "Stereo with a handheld remote" : model }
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
  @StateObject private var placement = DirectoryAd()
  @EnvironmentObject private var ads: Advertising
  @EnvironmentObject private var purchase: LifetimePurchase
  @Environment(\.scenePhase) private var scene

  private var canShowAd: Bool {
    purchase.access == .free && ads.verifiedThisVisit && ads.ready && !ads.suppressInlineAds && scene != .background
  }

  @ViewBuilder private var sponsoredCard: some View {
    if canShowAd, let ad = placement.ad {
      DirectoryAdCard(ad: ad)
        .accessibilityIdentifier("supported-devices-ad")
        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
    }
  }

  var body: some View {
    List {
      if let directory = DeviceDirectory.bundled {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          ForEach(["Audio", "Infrared"], id: \.self) { category in
            Section(category == "Audio" ? "Stereos and music players" : "Infrared blasters") {
              let families = directory.families.filter { $0.category == category }
              ForEach(families) { family in
                NavigationLink(family.displayName) {
                  List {
                    Section { Text(family.controls) }
                    results(directory.matches("", family: family), family, includeAd: true)
                  }.navigationTitle(family.displayName)
                }
                if category == "Audio", family.id == families.prefix(3).last?.id { sponsoredCard }
              }
            }
          }
        } else {
          let groups = directory.families.map { ($0, directory.matches(query, family: $0)) }.filter { !$0.1.isEmpty }
          if groups.isEmpty {
            ContentUnavailableView("No matching models", systemImage: "magnifyingglass",
              description: Text("Try the brand or model number on your stereo. Even if it isn’t listed, you can still try Find my stereo."))
          }
          ForEach(groups, id: \.0.id) { family, matches in
            Section(family.displayName) { results(matches, family, includeAd: family.id == groups.first?.0.id) }
          }
        }
      } else {
        Text("The device list couldn’t load. Try opening it again.")
      }
    }
    .task(id: canShowAd) {
      guard canShowAd, let id = ads.directoryID else { placement.clear(); return }
      placement.load(id: id)
    }
    .navigationTitle("Supported devices")
    .toolbar(.visible, for: .navigationBar)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Brand or model number")
  }

  private func results(_ matches: [DeviceDirectory.Match], _ family: DeviceDirectory.Family, includeAd: Bool) -> some View {
    ForEach(matches) { match in
      NavigationLink {
        List {
          let label = HardwareArt.label(brand: match.group.brand, model: match.model)
          if let asset = HardwareArt.asset(label) {
            Section {
              ProductModelPreview(label: label, asset: asset)
            } footer: {
              Text("Your model may look slightly different.")
            }
          }
          Section(match.group.brand) { Text(match.displayName).font(.headline); Text(family.controls) }
          if !match.group.note.isEmpty { Section("Setup") { Text(match.group.note) } }
          Section("About this listing") {
            Text(match.group.evidence)
            if let url = URL(string: match.group.source), url.scheme == "https" {
              Link("More about this model", destination: url)
            }
          }
        }.navigationTitle(match.displayName).navigationBarTitleDisplayMode(.inline)
      } label: {
        VStack(alignment: .leading) {
          Text(match.displayName)
          Text(match.group.brand).font(.caption).foregroundStyle(.secondary)
        }
      }
      if includeAd, match.id == matches.prefix(3).last?.id { sponsoredCard }
    }
  }
}

@MainActor
private final class DirectoryAd: NSObject, ObservableObject, NativeAdLoaderDelegate {
  @Published private(set) var ad: NativeAd?
  private var loader: AdLoader?

  func load(id: String) {
    guard loader == nil, ad == nil else { return }
    let loader = AdLoader(adUnitID: id, rootViewController: nil, adTypes: [.native], options: nil)
    self.loader = loader
    loader.delegate = self
    loader.load(Request())
  }

  func clear() {
    loader?.delegate = nil
    loader = nil
    ad = nil
  }

  func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) {
    guard loader === adLoader else { return }
    ad = nativeAd
  }

  func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: Error) {
    if loader === adLoader { loader = nil }
  }
}

private struct DirectoryAdCard: UIViewRepresentable {
  let ad: NativeAd

  func makeUIView(context: Context) -> NativeAdView {
    let view = NativeAdView()
    let badge = UILabel()
    badge.font = .preferredFont(forTextStyle: .caption1)
    badge.textColor = .secondaryLabel
    badge.text = "Advertisement"

    let headline = UILabel()
    headline.font = .preferredFont(forTextStyle: .headline)
    headline.adjustsFontForContentSizeCategory = true
    headline.numberOfLines = 0
    let icon = UIImageView()
    icon.contentMode = .scaleAspectFit
    let title = UIStackView(arrangedSubviews: [icon, headline])
    title.alignment = .center
    title.spacing = 10
    let media = MediaView()
    media.contentMode = .scaleAspectFit
    let action = UIButton(type: .system)
    action.configuration = .tinted()
    action.isUserInteractionEnabled = false // The SDK handles taps on registered assets.

    let stack = UIStackView(arrangedSubviews: [badge, title, media, action])
    stack.axis = .vertical
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      stack.topAnchor.constraint(equalTo: view.topAnchor),
      stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      icon.widthAnchor.constraint(equalToConstant: 40), icon.heightAnchor.constraint(equalToConstant: 40),
      media.heightAnchor.constraint(equalToConstant: 144),
      action.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
    ])
    view.headlineView = headline
    view.iconView = icon
    view.mediaView = media
    view.callToActionView = action
    return view
  }

  func updateUIView(_ view: NativeAdView, context: Context) {
    guard view.nativeAd !== ad else { return }
    (view.headlineView as? UILabel)?.text = ad.headline
    (view.iconView as? UIImageView)?.image = ad.icon?.image
    view.iconView?.isHidden = ad.icon?.image == nil
    view.mediaView?.mediaContent = ad.mediaContent
    (view.callToActionView as? UIButton)?.setTitle(ad.callToAction, for: .normal)
    view.nativeAd = ad
  }

  func sizeThatFits(_ proposal: ProposedViewSize, uiView: NativeAdView, context: Context) -> CGSize? {
    guard let width = proposal.width else { return nil }
    return uiView.systemLayoutSizeFitting(CGSize(width: width, height: 0),
      withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
  }
}
