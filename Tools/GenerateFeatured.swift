// Generates Rydr/Resources/Featured.json by pulling each curated road's real geometry from
// OpenStreetMap (Overpass), stitching + clipping it, and scoring curvature with the app's
// own GeoMath/Curvature. Output is an UNVETTED starter set — the owner must verify each
// route's start/end, pavement, and current status (az511.gov) before launch (plan Appendix A).
//
// To regenerate (edit the `specs` list below to add/adjust roads, then run):
//
//   cd Rydr   # the project root containing Rydr.xcodeproj
//   xcrun swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" -parse-as-library \
//     Rydr/Core/Geo/GeoMath.swift Rydr/Core/Geo/Curvature.swift Rydr/Core/Geo/BoundingBox.swift \
//     Rydr/Features/Discovery/DiscoveryTuning.swift Tools/GenerateFeatured.swift \
//     -o /tmp/gen_featured && /tmp/gen_featured
//
// Note: this file is under Tools/ (outside the Rydr/ app group) so it is NOT compiled into
// the app; it defines its own minimal Coordinate to compile standalone with the shared geo code.

import Foundation
import CoreLocation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Coordinate: Codable, Equatable, Hashable {
    var latitude: Double
    var longitude: Double
    init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
}

// Per-road spec. `selector` is an Overpass tag filter; `bbox` both scopes the query and
// clips the result (used to keep e.g. Apache Trail to the paved Tortilla Flat section).
struct Spec {
    let id: String
    let name: String
    let region: String
    let blurb: String
    let selector: String
    let bbox: BoundingBox
}

func bb(_ s: Double, _ w: Double, _ n: Double, _ e: Double) -> BoundingBox {
    BoundingBox(south: s, west: w, north: n, east: e)
}

let specs: [Spec] = [
    // Tucson
    Spec(id: "mt-lemmon", name: "Mt. Lemmon — Catalina Highway", region: "Tucson",
         blurb: "The flagship: ~25 mi of continuous curves climbing past 9,000 ft. Snow/ice up top in winter; watch for cyclists and enforcement.",
         selector: #"["name"~"Catalina Highway|General Hitchcock Highway|Mount Lemmon"]"#,
         bbox: bb(32.28, -110.80, 32.45, -110.68)),
    Spec(id: "gates-pass", name: "Gates Pass Road", region: "Tucson",
         blurb: "Short, tight, and scenic through the Tucson Mountains. No trailers or large vehicles; packed at sunset.",
         selector: #"["name"~"gates pass",i]"#,
         bbox: bb(32.19, -111.12, 32.26, -111.02)),
    Spec(id: "kitt-peak", name: "Kitt Peak (SR-386)", region: "Tucson",
         blurb: "A clean climb to the observatory with good curves. Check gate/access hours before you go.",
         selector: #"["ref"~"AZ 386"]"#,
         bbox: bb(31.88, -111.63, 31.98, -111.55)),
    Spec(id: "sr83", name: "SR-83 (Sonoita)", region: "Tucson",
         blurb: "Flowing grassland sweepers on great pavement south toward Sonoita.",
         selector: #"["ref"~"AZ 83|SR 83|State Route 83",i]"#,
         bbox: bb(31.68, -110.70, 32.00, -110.55)),
    Spec(id: "redington", name: "Redington Pass Road (paved)", region: "Tucson",
         blurb: "Twisty paved section east of Tucson. Pavement ends and turns to dirt farther out — this covers the paved stretch only.",
         selector: #"["name"~"redington",i]"#,
         bbox: bb(32.20, -110.69, 32.35, -110.53)),
    // Phoenix
    Spec(id: "apache-trail", name: "Apache Trail (paved)", region: "Phoenix",
         blurb: "Curate only the paved Apache Junction → Tortilla Flat section. Beyond Tortilla Flat is 4WD-only primitive road, repeatedly closed — do not continue.",
         selector: #"["name"~"apache trail",i]"#,
         bbox: bb(33.40, -111.58, 33.53, -111.38)),
    Spec(id: "bush-highway", name: "Bush Highway", region: "Phoenix",
         blurb: "Desert sweepers along the Salt River in the east valley.",
         selector: #"["name"~"Bush Highway"]"#,
         bbox: bb(33.49, -111.68, 33.66, -111.53)),
    Spec(id: "bartlett-dam", name: "Bartlett Dam Road", region: "Phoenix",
         blurb: "Desert twisties running out to the lake northeast of Phoenix.",
         selector: #"["name"~"bartlett dam",i]"#,
         bbox: bb(33.76, -111.74, 33.90, -111.58)),
    Spec(id: "yarnell-hill", name: "Yarnell Hill (SR-89)", region: "Phoenix",
         blurb: "Famous descending switchbacks about 1.5 hr northwest of Phoenix.",
         selector: #"["ref"~"AZ 89"]"#,
         bbox: bb(34.20, -112.78, 34.26, -112.71)),
    // Stretch
    Spec(id: "oak-creek", name: "Oak Creek Canyon (SR-89A)", region: "Stretch",
         blurb: "Spectacular Sedona–Flagstaff canyon switchbacks. ~2 hr north and tourist-heavy on weekends.",
         selector: #"["ref"~"AZ 89A"]"#,
         bbox: bb(34.90, -111.76, 35.06, -111.68)),
    Spec(id: "salt-river-canyon", name: "Salt River Canyon (US-60)", region: "Stretch",
         blurb: "Dramatic canyon descent between Globe and Show Low, ~2.5 hr out.",
         selector: #"["ref"~"US 60"]"#,
         bbox: bb(33.75, -110.55, 33.86, -110.44)),
]

// MARK: - Output shape

struct CuratedRoute: Codable {
    let id: String
    let name: String
    let region: String
    let blurb: String
    let lengthKm: Double
    let curvatureScore: Double
    let polyline: [Coordinate]
}
struct FeaturedFile: Codable {
    let version: Int
    let note: String
    let routes: [CuratedRoute]
}

// MARK: - Overpass fetch

func fetchWays(selector: String, bbox: BoundingBox) async -> [[Coordinate]] {
    let query = """
    [out:json][timeout:25];
    (way["highway"]\(selector)(\(bbox.queryString)););
    out geom;
    """
    var req = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
    req.httpMethod = "POST"
    req.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
    req.httpBody = query.data(using: .utf8)
    req.timeoutInterval = 40
    guard let (data, _) = try? await URLSession.shared.data(for: req) else { return [] }
    struct R: Decodable { let elements: [E]; struct E: Decodable { let type: String; let geometry: [G]?; struct G: Decodable { let lat: Double; let lon: Double } } }
    guard let r = try? JSONDecoder().decode(R.self, from: data) else { return [] }
    return r.elements.compactMap { e in
        guard e.type == "way", let g = e.geometry, g.count >= 2 else { return nil }
        return g.map { Coordinate(latitude: $0.lat, longitude: $0.lon) }
    }
}

func stitch(_ ways: [[Coordinate]]) -> [Coordinate] {
    guard var chain = ways.first else { return [] }
    var remaining = Array(ways.dropFirst())
    while !remaining.isEmpty {
        let end = chain.last!
        var bestIdx = 0, bestDist = Double.infinity, reversed = false
        for (i, w) in remaining.enumerated() {
            let dStart = GeoMath.distance(end, w.first!)
            let dEnd = GeoMath.distance(end, w.last!)
            if dStart < bestDist { bestDist = dStart; bestIdx = i; reversed = false }
            if dEnd < bestDist { bestDist = dEnd; bestIdx = i; reversed = true }
        }
        var w = remaining.remove(at: bestIdx)
        if reversed { w.reverse() }
        if GeoMath.distance(chain.last!, w.first!) < 1 { w.removeFirst() }
        chain.append(contentsOf: w)
    }
    return chain
}

func clip(_ pts: [Coordinate], to b: BoundingBox) -> [Coordinate] {
    func inside(_ c: Coordinate) -> Bool {
        c.latitude >= b.south && c.latitude <= b.north && c.longitude >= b.west && c.longitude <= b.east
    }
    var best: [Coordinate] = [], cur: [Coordinate] = []
    for p in pts {
        if inside(p) { cur.append(p) } else { if cur.count > best.count { best = cur }; cur = [] }
    }
    if cur.count > best.count { best = cur }
    return best
}

@main
struct Gen {
    static func main() async {
        var routes: [CuratedRoute] = []
        for spec in specs {
            let ways = await fetchWays(selector: spec.selector, bbox: spec.bbox)
            let stitched = clip(stitch(ways), to: spec.bbox)
            let result = Curvature.score(stitched)
            let status = stitched.count >= DiscoveryTuning.minResampledPoints ? "ok" : "SPARSE"
            print(String(format: "%-22@ ways=%2d pts=%4d len=%.1fkm score=%4.0f  %@",
                         spec.id as NSString, ways.count, stitched.count, result.lengthKm, result.score, status as NSString))
            guard stitched.count >= 4 else { continue }
            routes.append(CuratedRoute(
                id: spec.id, name: spec.name, region: spec.region, blurb: spec.blurb,
                lengthKm: (result.lengthKm * 10).rounded() / 10,
                curvatureScore: result.score.rounded(),
                polyline: stitched
            ))
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        let file = FeaturedFile(
            version: 1,
            note: "Auto-derived from OpenStreetMap geometry. UNVETTED starter set — owner must verify start/end, pavement, and current status (az511.gov) before launch (plan Appendix A).",
            routes: routes
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try! enc.encode(file)
        let out = "/Users/lahiruhome/Desktop/Rydr/Rydr/Resources/Featured.json"
        try! FileManager.default.createDirectory(atPath: "/Users/lahiruhome/Desktop/Rydr/Rydr/Resources", withIntermediateDirectories: true)
        try! data.write(to: URL(fileURLWithPath: out))
        print("\nWrote \(routes.count) routes to \(out) (\(data.count) bytes)")
    }
}
