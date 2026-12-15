import SwiftUI
import WebKit

@main
struct DJDavindskiApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            WebScreen(url: URL(string: "https://davidsterke-sketch.github.io/-dj-davindski-verzoekjes/dashboard.html")!)
                .tabItem { Label("DJ-dashboard", systemImage: "headphones") }
                .tag(0)
            WebScreen(url: URL(string: "https://davidsterke-sketch.github.io/-dj-davindski-verzoekjes/")!)
                .tabItem { Label("Verzoekjes", systemImage: "music.note.list") }
                .tag(1)
            VStack(spacing: 20) {
                Image(systemName: "paperplane.circle.fill")
                    .font(.system(size: 62))
                    .foregroundStyle(.purple)
                Text("Telegram-meldingen")
                    .font(.title2.bold())
                Text("Nieuwe muziekverzoekjes ontvang je in de DJ Davindski Telegram-bot.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Link("Open Telegram-bot", destination: URL(string: "https://t.me/DJDavindskiverzoekjesbot")!)
                    .buttonStyle(.borderedProminent)
            }
            .padding()
            .tabItem { Label("Meldingen", systemImage: "bell") }
            .tag(2)
        }
        .tint(.purple)
    }
}

struct WebScreen: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.contentInsetAdjustmentBehavior = .automatic
        web.isOpaque = false
        web.backgroundColor = UIColor(red: 0.06, green: 0.04, blue: 0.10, alpha: 1)
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
