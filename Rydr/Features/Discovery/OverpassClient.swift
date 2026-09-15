import Foundation

/// A drivable road returned by Overpass, with its geometry inlined (`out geom;`).
/// Codable so the tile cache can store raw results and re-score them without re-fetching.
struct OverpassWay: Codable, Identifiable, Hashable {
    let id: Int
    var name: String?
    var highway: String
    var surface: String?
    var coordinates: [Coordinate]
}

enum OverpassError: Error, LocalizedError {
    case http(Int)
    case network
    case decoding

    var errorDescription: String? {
        switch self {
        case .http(let code) where code == 429 || code == 504:
            return "The road database is busy right now. Try again in a moment."
        case .http:
            return "Couldn't reach the road database. Try again."
        case .network:
            return "You appear to be offline. Discovery needs a connection."
        case .decoding:
            return "Got an unexpected response from the road database."
        }
    }
}

/// Queries the public Overpass API (OpenStreetMap) for drivable roads in a box. No SDK,
/// no API key (plan §4). Caching lives in `TileCache`; this type just fetches + parses.
struct OverpassClient {
    var endpoint = URL(string: "https://overpass-api.de/api/interpreter")!
    var session: URLSession = .shared

    func fetchRoads(in box: BoundingBox) async throws -> [OverpassWay] {
        let filter = DiscoveryTuning.highwayWhitelist.joined(separator: "|")
        let query = """
        [out:json][timeout:25];
        (way["highway"~"^(\(filter))$"](\(box.queryString)););
        out geom;
        """

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = query.data(using: .utf8)
        request.timeoutInterval = 30

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw OverpassError.network
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw OverpassError.http(http.statusCode)
        }

        do {
            let decoded = try JSONDecoder().decode(OverpassResponse.self, from: data)
            return decoded.elements.compactMap { $0.asWay }
        } catch {
            throw OverpassError.decoding
        }
    }
}

// MARK: - Wire format

private struct OverpassResponse: Decodable {
    let elements: [Element]
}

private struct Element: Decodable {
    let type: String
    let id: Int
    let tags: [String: String]?
    let geometry: [Geom]?

    struct Geom: Decodable { let lat: Double; let lon: Double }

    var asWay: OverpassWay? {
        guard type == "way",
              let geometry, geometry.count >= 2,
              let highway = tags?["highway"] else { return nil }
        return OverpassWay(
            id: id,
            name: tags?["name"],
            highway: highway,
            surface: tags?["surface"],
            coordinates: geometry.map { Coordinate(latitude: $0.lat, longitude: $0.lon) }
        )
    }
}
