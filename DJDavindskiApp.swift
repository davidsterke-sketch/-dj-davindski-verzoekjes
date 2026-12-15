import SwiftUI
import Foundation
import Security

private enum AppSettings {
    static let project = URL(string: "https://umxvfaoyshqkdirnnaqv.supabase.co")!
    // Supabase public publishable key. Never put a service-role key in the app.
    static let publishableKey = "sb_publishable_MTH963_JOzO4t9bFmrP3ag_1bmmh1fj"
    static let telegram = URL(string: "https://t.me/DJDavindskiverzoekjesbot")!
}

@main
struct DJDavindskiApp: App {
    @StateObject private var store = DJStore()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .task { await store.restoreSession() }
        }
    }
}

struct MusicRequest: Identifiable, Decodable {
    let id: UUID
    let artist: String
    let track: String
    let guest: String?
    let status: String
    let created_at: String
    var date: Date? { ISO8601DateFormatter().date(from: created_at) }
}

private struct AuthResponse: Decodable {
    let access_token: String
    let refresh_token: String
}

private struct ServiceError: Decodable { let message: String?; let msg: String?; let error_description: String? }

private enum StoreError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return "Er is iets misgegaan." }
}

private enum Secrets {
    static func set(_ value: String, key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                     kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrAccount as String: key,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func clear() { for key in ["dj_access", "dj_refresh"] {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrAccount as String: key] as CFDictionary)
    }}
}

@MainActor
final class DJStore: ObservableObject {
    @Published var signedIn = false
    @Published var loading = false
    @Published var errorMessage: String?
    @Published var requests: [MusicRequest] = []
    @Published var sortFilter = "all"
    private var accessToken: String?
    private var refreshToken: String?

    var visibleRequests: [MusicRequest] { requests.filter { sortFilter == "all" || $0.status == sortFilter } }
    func count(_ status: String) -> Int { requests.filter { $0.status == status }.count }

    private func request(path: String, method: String = "GET", body: Data? = nil, authorized: Bool = false) async throws -> Data {
        guard let url = URL(string: path, relativeTo: AppSettings.project)?.absoluteURL else {
            throw StoreError.message("Ongeldig adres.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(AppSettings.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if authorized {
            guard let accessToken else { throw StoreError.message("Log opnieuw in.") }
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let description = try? JSONDecoder().decode(ServiceError.self, from: data)
            if status == 401 { throw StoreError.message("Je sessie is verlopen. Log opnieuw in.") }
            if status == 403 { throw StoreError.message("Je account heeft nog geen DJ-toegang.") }
            throw StoreError.message(description?.error_description ?? description?.message ?? description?.msg ?? "Verbinding mislukt (\(status)).")
        }
        return data
    }

    func restoreSession() async {
        guard let saved = Secrets.get("dj_refresh") else { return }
        refreshToken = saved
        await renewSession()
    }

    func login(email: String, password: String) async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let credentials = ["email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                               "password": password]
            let body = try JSONSerialization.data(withJSONObject: credentials)
            let data = try await request(path: "/auth/v1/token?grant_type=password", method: "POST", body: body)
            let session = try JSONDecoder().decode(AuthResponse.self, from: data)
            save(session)
            try await load()
            signedIn = true
        } catch { errorMessage = error.localizedDescription }
    }

    private func save(_ session: AuthResponse) {
        accessToken = session.access_token
        refreshToken = session.refresh_token
        Secrets.set(session.access_token, key: "dj_access")
        Secrets.set(session.refresh_token, key: "dj_refresh")
    }

    private func renewSession() async {
        guard let refreshToken else { return }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
            let data = try await request(path: "/auth/v1/token?grant_type=refresh_token", method: "POST", body: body)
            save(try JSONDecoder().decode(AuthResponse.self, from: data))
            try await load()
            signedIn = true
        } catch {
            logout()
        }
    }

    func logout() {
        Secrets.clear()
        accessToken = nil
        refreshToken = nil
        signedIn = false
        requests = []
        errorMessage = nil
    }

    private func load() async throws {
        let data = try await request(path: "/rest/v1/music_requests?select=id,artist,track,guest,status,created_at&order=created_at.desc&limit=300", authorized: true)
        requests = try JSONDecoder().decode([MusicRequest].self, from: data)
    }

    func refresh() async {
        guard signedIn else { return }
        do { try await load(); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    func changeStatus(_ id: UUID, to newStatus: String) async {
        do {
            let body = try JSONSerialization.data(withJSONObject: ["status": newStatus])
            let dataPath = "/rest/v1/music_requests?id=eq.\(id.uuidString.lowercased())"
            _ = try await request(path: dataPath, method: "PATCH", body: body, authorized: true)
            try await load()
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func submit(artist: String, track: String, guest: String) async -> Bool {
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let track = track.trimmingCharacters(in: .whitespacesAndNewlines)
        let guest = guest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !artist.isEmpty, !track.isEmpty else { errorMessage = "Vul artiest en nummer in."; return false }
        guard artist.count <= 100, track.count <= 120, guest.count <= 60 else { errorMessage = "De tekst is te lang."; return false }
        do {
            // Public INSERT only. DJ request data is never read using the public role.
            let payload: [String: Any] = ["artist": artist, "track": track,
                                          "guest": guest.isEmpty ? NSNull() : guest]
            let body = try JSONSerialization.data(withJSONObject: payload)
            _ = try await request(path: "/rest/v1/music_requests", method: "POST", body: body)
            errorMessage = nil
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
}

private enum DJPalette {
    static let background = Color(red: 0.045, green: 0.038, blue: 0.09)
    static let card = Color(red: 0.13, green: 0.10, blue: 0.20)
    static let violet = Color(red: 0.73, green: 0.46, blue: 0.99)
    static let pink = Color(red: 0.99, green: 0.51, blue: 0.81)
}

struct RootView: View {
    @EnvironmentObject private var store: DJStore
    @State private var selection = 0
    var body: some View {
        TabView(selection: $selection) {
            NavigationStack { DashboardView() }
                .tabItem { Label("DJ Dashboard", systemImage: "headphones") }.tag(0)
            NavigationStack { GuestRequestView() }
                .tabItem { Label("Verzoekje", systemImage: "music.note.list") }.tag(1)
            NavigationStack { SettingsView() }
                .tabItem { Label("Meer", systemImage: "gearshape") }.tag(2)
        }
        .tint(DJPalette.violet)
        .background(DJPalette.background)
    }
}

struct DashboardView: View {
    @EnvironmentObject private var store: DJStore
    @State private var email = ""
    @State private var password = ""
    var body: some View {
        Group {
            if store.signedIn {
                ScrollView {
                    VStack(spacing: 16) {
                        HStack(spacing: 10) {
                            countCard("Nieuw", store.count("new"), "sparkles")
                            countCard("Wachtrij", store.count("queued"), "list.bullet")
                            countCard("Gedraaid", store.count("played"), "checkmark")
                        }
                        Picker("Filter", selection: $store.sortFilter) {
                            Text("Alles").tag("all")
                            Text("Nieuw").tag("new")
                            Text("Wachtrij").tag("queued")
                            Text("Gedraaid").tag("played")
                        }.pickerStyle(.segmented)
                        if store.visibleRequests.isEmpty {
                            ContentUnavailableView("Geen verzoekjes", systemImage: "music.note", description: Text("Nieuwe verzoekjes verschijnen hier automatisch na verversen."))
                                .padding(.top, 40)
                        }
                        ForEach(store.visibleRequests) { item in
                            RequestRow(item: item)
                        }
                        if let error = store.errorMessage {
                            Text(error).font(.footnote).foregroundStyle(.pink)
                        }
                    }.padding()
                }
                .refreshable { await store.refresh() }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel("Vernieuwen")
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Image(systemName: "headphones.circle.fill")
                            .font(.system(size: 66)).foregroundStyle(DJPalette.violet)
                        Text("Welkom, DJ Davindski")
                            .font(.largeTitle.bold())
                        Text("Log in om je verzoekjes te bekijken en te beheren.")
                            .foregroundStyle(.secondary)
                        TextField("E-mailadres", text: $email)
                            .textContentType(.username).keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding().background(DJPalette.card, in: RoundedRectangle(cornerRadius: 12))
                        SecureField("Wachtwoord", text: $password)
                            .textContentType(.password)
                            .padding().background(DJPalette.card, in: RoundedRectangle(cornerRadius: 12))
                        Button {
                            Task { await store.login(email: email, password: password) }
                        } label: {
                            if store.loading { ProgressView().tint(.black) }
                            else { Text("Inloggen").fontWeight(.bold()) }
                        }
                        .frame(maxWidth: .infinity).padding()
                        .background(DJPalette.violet, in: RoundedRectangle(cornerRadius: 13))
                        .foregroundStyle(.black)
                        .disabled(store.loading)
                        if let error = store.errorMessage { Text(error).foregroundStyle(.pink) }
                    }.padding(24)
                }
            }
        }
        .background(DJPalette.background)
        .navigationTitle("DJ Dashboard")
    }

    private func countCard(_ title: String, _ amount: Int, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text("\(amount)").font(.title.bold()).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(DJPalette.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct RequestRow: View {
    @EnvironmentObject private var store: DJStore
    let item: MusicRequest
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(label, systemImage: item.status == "played" ? "checkmark.circle" : "music.note")
                    .font(.caption.weight(.bold)).foregroundStyle(DJPalette.pink)
                Spacer()
                Text(item.date?.formatted(date: .abbreviated, time: .shortened) ?? "")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text(item.track).font(.title3.bold())
            Label(item.artist, systemImage: "mic").foregroundStyle(.secondary)
            Label(item.guest?.isEmpty == false ? item.guest! : "Anoniem", systemImage: "person")
                .foregroundStyle(.secondary)
            HStack {
                if item.status != "new" { action("Nieuw", "new") }
                if item.status != "queued" { action("Wachtrij", "queued") }
                if item.status != "played" { action("Gedraaid", "played") }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DJPalette.card, in: RoundedRectangle(cornerRadius: 18))
    }
    private var label: String { ["new": "Nieuw", "queued": "In wachtrij", "played": "Gedraaid"][item.status] ?? item.status }
    private func action(_ title: String, _ status: String) -> some View {
        Button(title) { Task { await store.changeStatus(item.id, to: status) } }
            .tint(status == "played" ? .green : DJPalette.violet)
    }
}

struct GuestRequestView: View {
    @EnvironmentObject private var store: DJStore
    @State private var artist = ""
    @State private var track = ""
    @State private var guest = ""
    @State private var sending = false
    @State private var sent = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "music.mic.circle.fill")
                    .font(.system(size: 70)).foregroundStyle(DJPalette.pink)
                Text("Jouw nummer. Mijn beats.").font(.largeTitle.bold())
                Text("Vraag een nummer aan bij DJ Davindski!").foregroundStyle(.secondary)
                Group {
                    TextField("Artiest *", text: $artist)
                    TextField("Titel *", text: $track)
                    TextField("Jouw naam (optioneel)", text: $guest)
                }
                .textInputAutocapitalization(.words)
                .padding().background(DJPalette.card, in: RoundedRectangle(cornerRadius: 12))
                Button {
                    sending = true
                    Task {
                        let ok = await store.submit(artist: artist, track: track, guest: guest)
                        if ok { artist = ""; track = ""; guest = ""; sent = true }
                        sending = false
                    }
                } label: {
                    HStack { Spacer(); if sending { ProgressView().tint(.black) }
                        else { Label("Verstuur verzoekje", systemImage: "paperplane.fill") }; Spacer() }
                        .fontWeight(.bold).padding()
                }
                .background(DJPalette.pink, in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(.black)
                .disabled(sending || artist.trimmingCharacters(in: .whitespaces).isEmpty || track.trimmingCharacters(in: .whitespaces).isEmpty)
                if sent { Label("Verzoekje ontvangen! Veel plezier.", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                if let error = store.errorMessage { Text(error).foregroundStyle(.pink) }
            }.padding(24)
        }
        .background(DJPalette.background)
        .navigationTitle("Muziekverzoekje")
        .onChange(of: artist) { _, _ in sent = false }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: DJStore
    var body: some View {
        List {
            Section("Meldingen") {
                Link(destination: AppSettings.telegram) {
                    Label("Open Telegram-bot", systemImage: "paperplane")
                }
                Text("Nieuwe muziekverzoekjes komen binnen via je bestaande Telegram-bot. Deze app verstuurt zelf nog geen iOS-pushmeldingen.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("DJ-account") {
                if store.signedIn {
                    Button("Uitloggen", role: .destructive) { store.logout() }
                } else {
                    Text("Log in op het tabblad DJ Dashboard.")
                }
            }
            Section("Over") {
                LabeledContent("App", value: "DJ Davindski")
                LabeledContent("Versie", value: "1.0")
            }
        }
        .scrollContentBackground(.hidden)
        .background(DJPalette.background)
        .navigationTitle("Instellingen")
    }
}
