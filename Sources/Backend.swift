import Foundation
struct RemoteTrack: Codable, Identifiable {
    let id: String
    let title: String
    let artist: String
    let streamURL: URL
    let album: String?
    let cover: String?
}
protocol RemoteLibraryProvider {
    func fetchTracks() async throws -> [RemoteTrack]
}
struct HTTPSLibraryProvider: RemoteLibraryProvider {
    let baseURL: URL
    let token: String
    func fetchTracks() async throws -> [RemoteTrack] {
        guard baseURL.scheme == "https" else { throw URLError(.secureConnectionFailed) }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/v1/tracks"))
        if !token.isEmpty { request.setValue("Bearer "+token, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode([RemoteTrack].self, from: data)
    }
}
