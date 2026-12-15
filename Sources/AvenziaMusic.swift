import SwiftUI
import UIKit
import AVFoundation
import MediaPlayer
import UniformTypeIdentifiers

struct Track: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var artist: String
    var file: String
    var favorite = false
    var album: String? = nil
    var coverFile: String? = nil
}

@MainActor final class Library: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var tracks: [Track] = []
    @Published var current: Track?
    @Published var playing = false
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var shuffle = false
    @Published var looping = false
    @Published var error: String?
    @Published var playlists: [String: [UUID]] = [:]
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var root: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    override init() {
        super.init()
        if let data = try? Data(contentsOf: root.appendingPathComponent("library.json")) { tracks = (try? JSONDecoder().decode([Track].self, from: data)) ?? [] }
        if let data = UserDefaults.standard.data(forKey: "playlists") { playlists = (try? JSONDecoder().decode([String:[UUID]].self, from: data)) ?? [:] }
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        commands.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        commands.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        commands.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next(-1) }; return .success }
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in Task { @MainActor in guard let self else { return }; self.position = self.player?.currentTime ?? 0 } }
    }
    func addRemoteDownload(_ track: RemoteTrack, audioURL: URL, coverURL: URL?) async throws {
        guard !tracks.contains(where: { $0.file.hasPrefix(track.id + ".") }) else { return }
        let ext = audioURL.pathExtension.isEmpty ? "audio" : audioURL.pathExtension
        let name = track.id + "." + ext
        let destination = root.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try FileManager.default.moveItem(at: audioURL, to: destination)
        var coverFile: String? = nil
        if let coverURL, let (data, response) = try? await URLSession.shared.data(from: coverURL), (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data), let jpg = image.jpegData(compressionQuality: 0.85) { let name = track.id + ".jpg"; if (try? jpg.write(to: root.appendingPathComponent(name), options: .atomic)) != nil { coverFile = name } }
        tracks.append(Track(title: track.title, artist: track.artist, file: name, album: track.album, coverFile: coverFile)); save()
    }
    func save() { do { try JSONEncoder().encode(tracks).write(to: root.appendingPathComponent("library.json"), options: .atomic); UserDefaults.standard.set(try JSONEncoder().encode(playlists), forKey: "playlists") } catch { self.error = error.localizedDescription } }
    func importFiles(_ urls: [URL]) async {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let name = UUID().uuidString + "." + url.pathExtension
                let destination = root.appendingPathComponent(name)
                try FileManager.default.copyItem(at: url, to: destination)
                let asset = AVURLAsset(url: destination)
                let metadata = (try? await asset.load(.commonMetadata)) ?? []
                var title = url.deletingPathExtension().lastPathComponent
                var artist = "Artiste inconnu"
                var album: String? = nil
                var coverFile: String? = nil
                for item in metadata {
                    if item.commonKey == .commonKeyTitle, let value = try? await item.load(.stringValue) { title = value }
                    if item.commonKey == .commonKeyArtist, let value = try? await item.load(.stringValue) { artist = value }
                    if item.commonKey == .commonKeyAlbumName { album = try? await item.load(.stringValue) }
                    if item.commonKey == .commonKeyArtwork, let data = try? await item.load(.dataValue), let image = UIImage(data: data), let jpg = image.jpegData(compressionQuality: 0.85) { let cover = UUID().uuidString + ".jpg"; try jpg.write(to: root.appendingPathComponent(cover)); coverFile = cover }
                }
                tracks.append(Track(title: title, artist: artist, file: name, album: album, coverFile: coverFile)); save()
            } catch { self.error = error.localizedDescription }
        }
    }
    func play(_ track: Track) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let newPlayer = try AVAudioPlayer(contentsOf: root.appendingPathComponent(track.file))
            player?.stop()
            player = newPlayer; newPlayer.delegate = self; current = track; duration = newPlayer.duration; position = 0; resume()
        } catch { self.error = error.localizedDescription }
    }
    func resume() { guard let player else { if let first = tracks.first { play(first) }; return }; playing = player.play(); updateNowPlaying() }
    func pause() { player?.pause(); playing = false; updateNowPlaying() }
    func toggle() { playing ? pause() : resume() }
    func seek(_ value: Double) { player?.currentTime = value; position = value; updateNowPlaying() }
    func next(_ step: Int = 1) { guard !tracks.isEmpty else { return }; let index = tracks.firstIndex(where: { $0.id == current?.id }) ?? 0; let alternatives = tracks.filter { $0.id != current?.id }; play(shuffle ? (alternatives.randomElement() ?? tracks[index]) : tracks[(index + step + tracks.count) % tracks.count]) }
    func favorite(_ track: Track) { if let i = tracks.firstIndex(where: { $0.id == track.id }) { tracks[i].favorite.toggle(); if current?.id == track.id { current = tracks[i] }; save() } }
    func updateNowPlaying() { guard let current else { return }; MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: current.title, MPMediaItemPropertyArtist: current.artist, MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: player?.currentTime ?? 0, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1 : 0] }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in if self.looping, let track = self.current { self.play(track) } else { self.next() } } }
}

@main struct AvenziaMusicApp: App {
    @StateObject private var library = Library()
    var body: some Scene { WindowGroup { RootView().environmentObject(library).preferredColorScheme(.dark) } }
}

struct RootView: View {
    @EnvironmentObject var library: Library
    @State private var tab = 0
    @State private var query = ""
    @State private var importing = false
    @State private var showPlayer = false
    @State private var newPlaylist = false
    @State private var playlistName = ""
    @AppStorage("serverURL") private var serverURL = ""
    let accent = Color(red: 0.72, green: 0.57, blue: 1)
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { home }.tabItem { Label("Accueil", systemImage: "house.fill") }.tag(0)
            NavigationStack { listPage("Recherche", tracks: library.tracks.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.artist.localizedCaseInsensitiveContains(query) }).searchable(text: $query) }.tabItem { Label("Recherche", systemImage: "magnifyingglass") }.tag(1)
            NavigationStack { collection }.tabItem { Label("Bibliothèque", systemImage: "square.stack.fill") }.tag(2)
            NavigationStack { settings }.tabItem { Label("Réglages", systemImage: "gearshape") }.tag(3)
        }.tint(accent)
        .safeAreaInset(edge: .bottom, spacing: 0) { if let track = library.current { HStack { Button { showPlayer = true } label: { HStack { artwork(44, track: track); VStack(alignment: .leading) { Text(track.title).font(.subheadline.bold()).lineLimit(1); Text(track.artist).font(.caption).foregroundStyle(.secondary) }; Spacer() }.foregroundStyle(.primary) }; Button { library.toggle() } label: { Image(systemName: library.playing ? "pause.fill" : "play.fill").font(.title2) }; Button { library.next() } label: { Image(systemName: "forward.fill") } }.padding(12).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22)).padding(.horizontal, 12).padding(.bottom, 4) } }
        .sheet(isPresented: $showPlayer) { PlayerView().environmentObject(library) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in switch result { case .success(let urls): Task { await library.importFiles(urls) }; case .failure(let error): library.error = error.localizedDescription } }
        .alert("Erreur", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) { Button("OK") { library.error = nil } } message: { Text(library.error ?? "") }
    }
    var settings: some View {
        Form {
            Section("Stockage") { Text("Mode local · Hors connexion"); Button("Importer des fichiers") { importing = true } }
            Section("Serveur Avenzia") { TextField("https://music.example.com", text: $serverURL).textInputAutocapitalization(.never).keyboardType(.URL); NavigationLink("Catalogue connecté") { ConnectedLibraryView(serverURL: serverURL).environmentObject(library) } }
            Section("Avenzia Music") { Text("Version " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")); UpdateView() }
        }.navigationTitle("Réglages")
    }
    var home: some View { ScrollView { VStack(alignment: .leading, spacing: 24) { VStack(alignment: .leading, spacing: 12) { Label("AVENZIA / MUSIC", systemImage: "waveform").font(.caption.bold()).tracking(3); Text("Ta musique.\nTon univers.").font(.system(size: 38, weight: .heavy, design: .rounded)); Text("Écoute librement, même hors connexion.").foregroundStyle(.white.opacity(0.75)); Button { importing = true } label: { Label("Importer ma musique", systemImage: "plus").font(.headline).padding(12).background(.white.opacity(0.16), in: Capsule()) }.buttonStyle(.plain) }.frame(maxWidth: .infinity, alignment: .leading).padding(24).background(LinearGradient(colors: [.purple.opacity(0.85), .indigo.opacity(0.45), .black], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 32)); Text("Tes morceaux").font(.title2.bold()); if library.tracks.isEmpty { ContentUnavailableView("Ta bibliothèque est vide", systemImage: "music.note.list", description: Text("Importe des fichiers audio depuis Fichiers.")) }; ForEach(library.tracks.prefix(12)) { trackRow($0) } }.padding() }.navigationTitle("Accueil") }
    var collection: some View { List { Section { Button { importing = true } label: { Label("Importer", systemImage: "plus.circle.fill") }; NavigationLink("Favoris") { listPage("Favoris", tracks: library.tracks.filter(\.favorite)) }; Button { newPlaylist = true } label: { Label("Nouvelle playlist", systemImage: "text.badge.plus") }; ForEach(library.playlists.keys.sorted(), id: \.self) { name in NavigationLink(name) { listPage(name, tracks: library.tracks.filter { library.playlists[name, default: []].contains($0.id) }) } } }; Section("Artistes") { ForEach(Array(Set(library.tracks.map(\.artist))).sorted(), id: \.self) { artist in NavigationLink(artist) { listPage(artist, tracks: library.tracks.filter { $0.artist == artist }) } } }; Section("Albums") { ForEach(Array(Set(library.tracks.compactMap(\.album))).sorted(), id: \.self) { album in NavigationLink(album) { listPage(album, tracks: library.tracks.filter { $0.album == album }) } } }; Section("Morceaux") { ForEach(library.tracks) { trackRow($0) } } }.navigationTitle("Bibliothèque").alert("Nouvelle playlist", isPresented: $newPlaylist) { TextField("Nom", text: $playlistName); Button("Créer") { let name = playlistName.trimmingCharacters(in: .whitespacesAndNewlines); if !name.isEmpty && library.playlists[name] == nil { library.playlists[name] = []; library.save() }; playlistName = "" }; Button("Annuler", role: .cancel) {} } }
    func listPage(_ title: String, tracks: [Track]) -> some View { List(tracks) { trackRow($0) }.navigationTitle(title).overlay { if tracks.isEmpty { ContentUnavailableView("Aucun morceau", systemImage: "music.note") } } }
    func trackRow(_ track: Track) -> some View { HStack(spacing: 12) { Button { library.play(track) } label: { HStack { artwork(48, track: track); VStack(alignment: .leading) { Text(track.title).font(.headline).lineLimit(1); Text(track.artist).font(.caption).foregroundStyle(.secondary) }; Spacer() }.foregroundStyle(.primary) }.buttonStyle(.plain); Menu { Button { library.favorite(track) } label: { Label(track.favorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: "heart") }; ForEach(library.playlists.keys.sorted(), id: \.self) { name in Button("Ajouter à \(name)") { if !library.playlists[name, default: []].contains(track.id) { library.playlists[name, default: []].append(track.id); library.save() } } } } label: { Image(systemName: track.favorite ? "heart.fill" : "ellipsis").foregroundStyle(accent).padding(8) } }.padding(.vertical, 4) }
}

func artwork(_ size: CGFloat, track: Track? = nil) -> some View { ZStack { if let file = track?.coverFile, let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first, let image = UIImage(contentsOfFile: base.appendingPathComponent(file).path) { Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipped() } else { RoundedRectangle(cornerRadius: size * 0.18).fill(LinearGradient(colors: [.indigo, .purple, .pink.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)); Image(systemName: "waveform").font(.system(size: size * 0.35, weight: .light)).foregroundStyle(.white) } }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.12)) }

struct PlayerView: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    var body: some View { GeometryReader { geo in ScrollView { VStack(spacing: 26) { Capsule().fill(.secondary).frame(width: 36, height: 5); HStack { Button { dismiss() } label: { Image(systemName: "chevron.down") }; Spacer(); Text("EN COURS DE LECTURE").font(.caption.bold()).tracking(2); Spacer(); Button { if let track = library.current { library.favorite(track) } } label: { Image(systemName: library.current?.favorite == true ? "heart.fill" : "heart") } }; artwork(max(1, min(geo.size.width - 40, 440)), track: library.current); VStack(spacing: 6) { Text(library.current?.title ?? "Aucun morceau").font(.largeTitle.bold()).multilineTextAlignment(.center); Text(library.current?.artist ?? "").foregroundStyle(.secondary) }; Slider(value: Binding(get: { library.position }, set: { library.seek($0) }), in: 0...max(library.duration, 1)); HStack { Text(time(library.position)); Spacer(); Text(time(library.duration)) }.font(.caption.monospacedDigit()).foregroundStyle(.secondary); HStack { Button { library.shuffle.toggle() } label: { Image(systemName: "shuffle").foregroundStyle(library.shuffle ? Color.purple : Color.secondary) }; Spacer(); Button { library.next(-1) } label: { Image(systemName: "backward.fill").font(.title) }; Spacer(); Button { library.toggle() } label: { Image(systemName: library.playing ? "pause.fill" : "play.fill").font(.system(size: 30)).frame(width: 76, height: 76).background(.white, in: Circle()).foregroundStyle(.black) }; Spacer(); Button { library.next() } label: { Image(systemName: "forward.fill").font(.title) }; Spacer(); Button { library.looping.toggle() } label: { Image(systemName: "repeat").foregroundStyle(library.looping ? Color.purple : Color.secondary) } }.buttonStyle(.plain) }.padding(28) } }.background(LinearGradient(colors: [.indigo.opacity(0.5), .black], startPoint: .top, endPoint: .bottom)).tint(.white) }
    func time(_ seconds: Double) -> String { let n = Int(max(0, seconds)); return String(format: "%d:%02d", n / 60, n % 60) }
}
struct UpdateView: View {
    struct Release: Decodable { let tag_name: String; let html_url: URL }
    @State private var message = ""
    @State private var releaseURL: URL?
    var body: some View {
        Button("Rechercher une mise à jour") { Task { await check() } }
        if !message.isEmpty { Text(message).font(.caption) }
        if let releaseURL { Link("Ouvrir la release GitHub", destination: releaseURL) }
    }
    func check() async {
        do {
            let url = URL(string: "https://api.github.com/repos/BestGameClips/Avenzia-Music/releases/latest")!
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let installed = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
            let latest = String(release.tag_name.drop(while: { $0 == "v" }))
            let available = latest.compare(installed, options: .numeric) == .orderedDescending
            message = available ? "Version \(latest) disponible. Installer via AltStore sans supprimer l’application." : "Application à jour."
            releaseURL = available ? release.html_url : nil
        } catch { message = "Impossible de vérifier les releases."; releaseURL = nil }
    }
}
