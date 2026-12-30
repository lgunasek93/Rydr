import Foundation
import CoreLocation

/// Native GPX 1.1 export and import with zero third-party dependencies (plan §2, §4).
/// Generates compliant GPX tracks from recorded drives and routes, and parses imported GPX files
/// into `ScenicRoute` candidates with curvature scores.
enum GPXService {

    // MARK: - Exporter

    /// Generates GPX 1.1 XML string from a recorded drive.
    static func generateGPX(for drive: DriveRecord, title: String? = nil) -> String {
        generateGPX(points: drive.points, startedAt: drive.startedAt, title: title)
    }

    /// Value-type variant of `generateGPX(for:title:)`. Takes plain `Sendable` values instead
    /// of a SwiftData model, so — unlike the rest of this MainActor-isolated-by-default type —
    /// it's safe to call from a detached task, keeping the O(points) XML build off the main
    /// actor when a drive's GPX is generated lazily for sharing (Phase 3).
    nonisolated static func generateGPX(points: [TrackPoint], startedAt: Date, title: String? = nil) -> String {
        let name = title ?? "Drive on \(startedAt.formatted(date: .abbreviated, time: .shortened))"
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Rydr iOS" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>\(escapeXML(name))</name>
            <time>\(isoFormatter.string(from: startedAt))</time>
          </metadata>
          <trk>
            <name>\(escapeXML(name))</name>
            <trkseg>

        """

        for pt in points {
            let lat = String(format: "%.6f", pt.latitude)
            let lon = String(format: "%.6f", pt.longitude)
            let timeStr = isoFormatter.string(from: pt.timestamp)
            var trkpt = "      <trkpt lat=\"\(lat)\" lon=\"\(lon)\">\n"
            trkpt += "        <time>\(timeStr)</time>\n"
            if pt.speed >= 0 {
                trkpt += "        <speed>\(String(format: "%.2f", pt.speed))</speed>\n"
            }
            if pt.course >= 0 {
                trkpt += "        <course>\(String(format: "%.1f", pt.course))</course>\n"
            }
            trkpt += "      </trkpt>\n"
            xml.append(trkpt)
        }

        xml.append("""
            </trkseg>
          </trk>
        </gpx>
        """)

        return xml
    }

    /// Generates GPX 1.1 XML string from a scenic route or coordinates.
    static func generateGPX(name: String, coordinates: [Coordinate]) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Rydr iOS" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>\(escapeXML(name))</name>
          </metadata>
          <trk>
            <name>\(escapeXML(name))</name>
            <trkseg>

        """

        for pt in coordinates {
            let lat = String(format: "%.6f", pt.latitude)
            let lon = String(format: "%.6f", pt.longitude)
            xml.append("      <trkpt lat=\"\(lat)\" lon=\"\(lon)\" />\n")
        }

        xml.append("""
            </trkseg>
          </trk>
        </gpx>
        """)

        return xml
    }

    /// Writes GPX XML to a temporary file for sharing via ShareLink.
    static func exportDriveToTemporaryFile(_ drive: DriveRecord) -> URL? {
        exportDriveToTemporaryFile(points: drive.points, startedAt: drive.startedAt)
    }

    /// Value-type variant of `exportDriveToTemporaryFile(_:)`. Safe to call off the main actor
    /// — see `generateGPX(points:startedAt:title:)`.
    nonisolated static func exportDriveToTemporaryFile(points: [TrackPoint], startedAt: Date) -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let timestamp = formatter.string(from: startedAt)
        let fileName = "Rydr_Drive_\(timestamp).gpx"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        let xml = generateGPX(points: points, startedAt: startedAt)
        do {
            try xml.write(to: tempURL, atomically: true, encoding: .utf8)
            return tempURL
        } catch {
            return nil
        }
    }

    /// Writes a route's GPX to a temporary file.
    static func exportRouteToTemporaryFile(name: String, coordinates: [Coordinate]) -> URL? {
        let safeName = name.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        let fileName = "Rydr_\(safeName.isEmpty ? "Road" : safeName).gpx"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        let xml = generateGPX(name: name, coordinates: coordinates)
        do {
            try xml.write(to: tempURL, atomically: true, encoding: .utf8)
            return tempURL
        } catch {
            return nil
        }
    }

    // MARK: - Importer

    /// Parses GPX data from a file or network into a `ScenicRoute`.
    static func parseRoute(from data: Data, fallbackName: String = "Imported Road") throws -> ScenicRoute {
        let parser = GPXParserDelegate()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser

        guard xmlParser.parse() else {
            throw xmlParser.parserError ?? NSError(domain: "GPXService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to parse GPX file."])
        }

        guard parser.coordinates.count >= 2 else {
            throw NSError(domain: "GPXService", code: -2, userInfo: [NSLocalizedDescriptionKey: "The GPX file does not contain enough track points."])
        }

        let curvatureResult = Curvature.score(parser.coordinates)
        let resolvedName = (parser.trackName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? parser.trackName!
            : fallbackName

        return ScenicRoute(
            name: resolvedName,
            polyline: parser.coordinates,
            curvatureScore: curvatureResult.score,
            lengthKm: curvatureResult.lengthKm,
            source: .algorithmic,
            savedAt: Date()
        )
    }

    /// Reads and parses GPX from a local file URL.
    static func parseRoute(from fileURL: URL) throws -> ScenicRoute {
        let shouldStopAccessing = fileURL.startAccessingSecurityScopedResource()
        defer {
            if shouldStopAccessing {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: fileURL)
        let fallback = fileURL.deletingPathExtension().lastPathComponent
        return try parseRoute(from: data, fallbackName: fallback)
    }

    nonisolated private static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

// MARK: - Native XML Parser Delegate

private final class GPXParserDelegate: NSObject, XMLParserDelegate {
    var coordinates: [Coordinate] = []
    var trackName: String?

    private var currentElement = ""
    private var accumulatedCharacters = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        accumulatedCharacters = ""

        if elementName == "trkpt" || elementName == "rtept" || elementName == "wpt" {
            if let latStr = attributeDict["lat"],
               let lonStr = attributeDict["lon"],
               let lat = Double(latStr),
               let lon = Double(lonStr) {
                coordinates.append(Coordinate(latitude: lat, longitude: lon))
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        accumulatedCharacters += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "name" && trackName == nil {
            let trimmed = accumulatedCharacters.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                trackName = trimmed
            }
        }
        currentElement = ""
    }
}
