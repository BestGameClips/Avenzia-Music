import SwiftUI
import AVKit
import AVFoundation
struct ConnectedLibraryView: View {
    let serverURL: String
    @EnvironmentObject var library: Library
    @State private var tracks: [RemoteTrack] = []
    @State private var message = ""
    @State private var player: AVPlayer?
    @State private var selected: RemoteTrack?
    @State private var downloading: Set<String> = []
    var body: some View {
        List {
            if let selected { Section("Streaming") { Text(selected.title).font(.headline); VideoPlayer(player: player).frame(height: 85); Button("Arrêter") { player?.pause(); player = nil; self.selected = nil } } }
            if !message.isEmpty { Text(message).font(.caption) }
            ForEach(tracks) { track in
                HStack {
                    AsyncImage(url: cover(track)) { image in image.resizable().scaledToFill() } placeholder: { RoundedRectangle(cornerRadius: 8).fill(.purple.opacity(0.3)) }.frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                    Button { library.pause(); player?.pause(); player = AVPlayer(url: track.streamURL); selected = track; try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true); player?.play() } label: { VStack(alignment: .leading) { Text(track.title).font(.headline); Text(track.artist + " · " + (track.album ?? "")).font(.caption).foregroundStyle(.secondary) } }.buttonStyle(.plain)
                    Spacer()
                    if downloading.contains(track.id) { ProgressView() } else { Button { Task { await download(track) } } label: { Image(systemName: library.tracks.contains(where: { $0.file.hasPrefix(track.id + ".") }) ? "checkmark.circle.fill" : "arrow.down.circle") }.buttonStyle(.borderless) }
                }
            }
        }.navigationTitle("Catalogue connecté").task { await load() }.refreshable { await load() }.onDisappear { player?.pause() }
    }
    func cover(_ track: RemoteTrack) -> URL? { guard let path = track.cover, let base = URL(string: serverURL) else { return nil }; return URL(string: path, relativeTo: base)?.absoluteURL }
    func load() async { do { guard let url = URL(string: serverURL), url.scheme == "https" else { throw URLError(.secureConnectionFailed) }; tracks = try await HTTPSLibraryProvider(baseURL: url, token: "").fetchTracks(); message = tracks.isEmpty ? "Catalogue vide" : "" } catch { message = "Serveur indisponible. Vos téléchargements restent dans la bibliothèque locale." } }
    func download(_ track: RemoteTrack) async { guard !library.tracks.contains(where: { $0.file.hasPrefix(track.id + ".") }) else { return }; downloading.insert(track.id); defer { downloading.remove(track.id) }; do { guard track.streamURL.scheme == "https" else { throw URLError(.secureConnectionFailed) }; let (url, response) = try await URLSession.shared.download(from: track.streamURL); guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }; try await library.addRemoteDownload(track, audioURL: url, coverURL: cover(track)); message = "Titre disponible hors connexion" } catch { message = error.localizedDescription } }
}
