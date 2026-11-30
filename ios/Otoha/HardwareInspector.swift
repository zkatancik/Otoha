import SwiftUI
import WebKit

enum ModelState { case loading, ready, unavailable }

/// Calibrated fittings on the HK 3700 and HK 3770 share the same enclosure coordinates.
struct HardwareGuide: View {
  var model = "HK 3770"
  @Binding var state: ModelState
  let rear: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      BenchSurface()
      if state != .ready {
        if rear {
          Image(systemName: "cable.connector").font(.system(size: 47)).foregroundStyle(Palette.graphite)
        } else {
          ModelPortrait(label: model).padding(14)
        }
      }
      if let asset = HardwareArt.asset(model) {
        ModelViewport(asset: asset, state: $state, rear: rear, reduceMotion: reduceMotion)
          .opacity(state == .ready ? 1 : 0).allowsHitTesting(false)
      }
    }
  }
}

private struct ModelViewport: UIViewRepresentable {
  let asset: String
  @Binding var state: ModelState
  let rear: Bool
  let reduceMotion: Bool

  func makeCoordinator() -> Coordinator { Coordinator(asset: asset, state: $state) }

  func makeUIView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.setURLSchemeHandler(context.coordinator, forURLScheme: "otoha")
    config.userContentController.add(context.coordinator, name: "modelState")
    let view = WKWebView(frame: .zero, configuration: config)
    view.isOpaque = false
    view.backgroundColor = .clear
    view.scrollView.backgroundColor = .clear
    view.scrollView.isScrollEnabled = false
    view.navigationDelegate = context.coordinator
    view.load(URLRequest(url: URL(string: "otoha://studio/index.html")!))
    return view
  }

  func updateUIView(_ view: WKWebView, context: Context) {
    guard state == .ready, context.coordinator.lastRear != rear else { return }
    context.coordinator.lastRear = rear
    view.callAsyncJavaScript(
      "window.turnTo(rear, reduceMotion)",
      arguments: ["rear": rear, "reduceMotion": reduceMotion],
      in: nil, in: .page, completionHandler: nil)
  }

  static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
    view.configuration.userContentController.removeScriptMessageHandler(forName: "modelState")
    view.stopLoading()
  }

  final class Coordinator: NSObject, WKURLSchemeHandler, WKScriptMessageHandler,
    WKNavigationDelegate
  {
    let asset: String
    var state: Binding<ModelState>
    var lastRear: Bool?

    init(asset: String, state: Binding<ModelState>) {
      self.asset = asset
      self.state = state
    }

    func userContentController(
      _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) {
      state.wrappedValue = (message.body as? String) == "ready" ? .ready : .unavailable
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
      Diagnostics.report(RemoteError("Web content terminated.", diagnosticCode: "web.processTerminated"), during: .modelViewer)
      state.wrappedValue = .unavailable
    }
    func webView(
      _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
      withError error: Error
    ) {
      Diagnostics.report(error, during: .modelViewer)
      state.wrappedValue = .unavailable
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
      guard let url = task.request.url, url.host == "studio" else {
        task.didFailWithError(URLError(.badURL))
        return
      }
      let file: URL?
      let mime: String
      switch url.path {
      case "/model.glb":
        file = Bundle.main.url(forResource: asset, withExtension: "glb", subdirectory: "models")
        mime = "model/gltf-binary"
      case "/studio.js", "/draco_decoder.js", "/index.html":
        file = Bundle.main.url(
          forResource: url.lastPathComponent, withExtension: nil, subdirectory: "ModelViewer")
        mime = url.pathExtension == "html" ? "text/html" : "text/javascript"
      default:
        file = nil
        mime = ""
      }
      guard let file, let bytes = try? Data(contentsOf: file, options: .mappedIfSafe) else {
        task.didFailWithError(URLError(.fileDoesNotExist))
        return
      }
      task.didReceive(
        URLResponse(
          url: url, mimeType: mime, expectedContentLength: bytes.count, textEncodingName: nil))
      task.didReceive(bytes)
      task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
  }
}
