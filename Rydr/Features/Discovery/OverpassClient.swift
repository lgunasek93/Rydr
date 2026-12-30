import Foundation

/// A drivable road returned by Overpass, with its geometry inlined (`out geom;`).
/// Codable so the tile cache can store raw results and re-score them without re-fetching.
struct OverpassWay: Codable, Identifiable, Hashable {
    let id: Int
    var name: String?
    var highway: String
    var surface: String?
    var maxspeed: String?
    var coordinates: [Coordinate]

    init(
        id: Int,
        name: String? = nil,
        highway: String,
        surface: String? = nil,
        maxspeed: String? = nil,
        coordinates: [Coordinate]
    ) {
        self.id = id
        self.name = name
        self.highway = highway
        self.surface = surface
        self.maxspeed = maxspeed
        self.coordinates = coordinates
    }

    enum CodingKeys: String, CodingKey {
        case id, name, highway, surface, maxspeed, coordinates
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        highway = try container.decode(String.self, forKey: .highway)
        surface = try container.decodeIfPresent(String.self, forKey: .surface)
        maxspeed = try container.decodeIfPresent(String.self, forKey: .maxspeed)
        coordinates = try container.decode([Coordinate].self, forKey: .coordinates)
    }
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

/// Queries the public Overpass API (OpenStreetMap) for drivable roads in a box.
/// Employs multiple public mirror endpoints with automatic failover in case of 429 (busy) or 504 (timeout).
struct OverpassClient {
    /// High-capacity public Overpass API instances for automatic failover.
    static let defaultEndpoints: [URL] = [
        URL(string: "https://overpass-api.de/api/interpreter")!,
        URL(string: "https://lz4.overpass-api.de/api/interpreter")!,
        URL(string: "https://overpass.kumi.systems/api/interpreter")!,
        URL(string: "https://overpass.private.coffee/api/interpreter")!
    ]

    var endpoints: [URL] = defaultEndpoints
    var session: URLSession = .shared

    func fetchRoads(in box: BoundingBox) async throws -> [OverpassWay] {
        let filter = DiscoveryTuning.highwayWhitelist.joined(separator: "|")
        let query = """
        [out:json][timeout:30];
        (way["highway"~"^(\(filter))$"](\(box.queryString)););
        out geom;
        """

        var lastError: Error = OverpassError.network

        for (index, endpoint) in endpoints.enumerated() {
            try Task.checkCancellation()

            do {
                return try await fetchRoadsFromEndpoint(endpoint, query: query)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as OverpassError {
                lastError = error
                switch error {
                case .http(let code) where code == 429 || code >= 500:
                    // Server is busy or timed out; fail over immediately to the next mirror
                    if index < endpoints.count - 1 {
                        continue
                    }
                default:
                    if index == endpoints.count - 1 {
                        throw error
                    }
                }
            } catch {
                if Task.isCancelled { throw CancellationError() }
                lastError = error
            }
        }

        throw lastError
    }

    private func fetchRoadsFromEndpoint(_ endpoint: URL, query: String) async throws -> [OverpassWay] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("RydrApp/1.0 (iOS; Driving Route Discovery)", forHTTPHeaderField: "User-Agent")
        request.httpBody = query.data(using: .utf8)
        request.timeoutInterval = 35

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled { throw CancellationError() }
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
            maxspeed: tags?["maxspeed"],
            coordinates: geometry.map { Coordinate(latitude: $0.lat, longitude: $0.lon) }
        )
    }
}
