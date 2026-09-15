import Foundation
import SwiftData

/// Owns the app's single on-device SwiftData store. All Rydr data is local (plan §4).
struct PersistenceController {
    static let shared = PersistenceController()

    /// In-memory container for SwiftUI previews and tests — never touches disk.
    static let preview = PersistenceController(inMemory: true)

    let container: ModelContainer

    private static let schema = Schema([
        DriveRecord.self,
        ScenicRoute.self,
        Vehicle.self,
    ])

    init(inMemory: Bool = false) {
        let config = ModelConfiguration(
            schema: Self.schema,
            isStoredInMemoryOnly: inMemory
        )
        do {
            container = try ModelContainer(for: Self.schema, configurations: [config])
        } catch {
            // A failure here means the local store is unusable. There is no meaningful
            // recovery at launch, so surface it loudly during development.
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }
}
