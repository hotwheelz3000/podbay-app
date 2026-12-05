import SafariServices
import SwiftUI
import WebKit

struct ContentView: View {
    @StateObject private var model = WebModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color(uiColor: model.pageColor ?? .systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                WebView(webView: model.webView)
                TabBar(model: model)
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)

            if let error = model.loadError {
                OfflineView(message: error, retry: model.retry)
                    .transition(.opacity)
            }

            if !model.hasLoaded {
                LaunchView()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.hasLoaded)
        .animation(.easeOut(duration: 0.2), value: model.loadError)
        .preferredColorScheme(model.isDarkPage.map { $0 ? .dark : .light })
        .sheet(item: $model.externalLink) { link in
            SafariView(url: link.url)
                .ignoresSafeArea()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.didEnterBackground()
            case .active: model.didBecomeActive()
            default: break
            }
        }
        .task {
            // Never leave the launch screen up if the first page is slow.
            try? await Task.sleep(for: .seconds(4))
            model.finishLaunchIfNeeded()
        }
    }
}

/// The native bottom bar: the site's own nav links plus Back and Forward.
private struct TabBar: View {
    @ObservedObject var model: WebModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(model.visibleTabs) { tab in
                Button { model.open(tab) } label: {
                    TabLabel(title: tab.title, symbol: tab.symbol, selected: model.isSelected(tab))
                }
            }
            if !model.moreTabs.isEmpty {
                Menu {
                    ForEach(model.moreTabs) { tab in
                        Button { model.open(tab) } label: {
                            Label(tab.title, systemImage: tab.symbol)
                        }
                    }
                } label: {
                    TabLabel(title: L10n.tabMore, symbol: "ellipsis", selected: model.moreTabs.contains(where: model.isSelected))
                }
            }
            Button(action: model.goBack) {
                TabLabel(title: L10n.tabBack, symbol: "chevron.backward", selected: false)
            }
            .disabled(!model.canGoBack)
            Button(action: model.goForward) {
                TabLabel(title: L10n.tabForward, symbol: "chevron.forward", selected: false)
            }
            .disabled(!model.canGoForward)
        }
        .buttonStyle(TabButtonStyle())
        .padding(.top, 7)
        .padding(.bottom, 3)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Divider() }
        .sensoryFeedback(.selection, trigger: model.currentPath)
    }
}

private struct TabLabel: View {
    let title: String
    let symbol: String
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: selected ? .semibold : .regular))
                .symbolVariant(selected ? .fill : .none)
                .frame(height: 26)
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        .opacity(isEnabled ? 1 : 0.35)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

private struct TabButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

private struct LaunchView: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if let icon = UIImage(named: "AppIcon", in: .module, with: nil) {
                Image(uiImage: icon)
                    .resizable()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }
}

private struct OfflineView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(L10n.offlineTitle)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(L10n.offlineRetry, action: retry)
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
    }
}

/// Hosts the model's single web view.
private struct WebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Links to other sites open in a sheet, so you never leave Podbay.
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let safari = SFSafariViewController(url: url)
        safari.dismissButtonStyle = .done
        return safari
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
