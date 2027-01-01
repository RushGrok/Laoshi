import Foundation
import SwiftData

/// Frozen sprint-5 schema. Used only to open old stores and to test migration.
enum LaoshiSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [KnownWord.self, Mistake.self]
    }

    @Model
    final class KnownWord {
        @Attribute(.unique) var hanzi: String
        var pinyin: String
        var english: String
        var timesSeen: Int
        var timesCorrect: Int
        var lastSeen: Date

        init(
            hanzi: String,
            pinyin: String,
            english: String,
            timesSeen: Int = 0,
            timesCorrect: Int = 0,
            lastSeen: Date = .now
        ) {
            self.hanzi = hanzi
            self.pinyin = pinyin
            self.english = english
            self.timesSeen = timesSeen
            self.timesCorrect = timesCorrect
            self.lastSeen = lastSeen
        }
    }

    @Model
    final class Mistake {
        var text: String
        var correction: String
        var date: Date

        init(text: String, correction: String, date: Date = .now) {
            self.text = text
            self.correction = correction
            self.date = date
        }
    }
}

/// Current on-device schema: SRS fields, linked mistakes, history, streak, tone hooks.
enum LaoshiSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            KnownWord.self,
            Mistake.self,
            ConversationSession.self,
            ConversationTurn.self,
            LearnerRecord.self,
            ToneErrorStat.self
        ]
    }
}

enum LaoshiMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [LaoshiSchemaV1.self, LaoshiSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [migrateV1toV2]
    }

    /// Adds SRS defaults, mistake follow-up fields, and the new history models.
    /// Existing words become due at `lastSeen` so they can come back immediately.
    static let migrateV1toV2 = MigrationStage.custom(
        fromVersion: LaoshiSchemaV1.self,
        toVersion: LaoshiSchemaV2.self,
        willMigrate: nil,
        didMigrate: { context in
            let words = try context.fetch(FetchDescriptor<KnownWord>())
            for word in words {
                if word.ease < SRSScheduler.minimumEase {
                    word.ease = SRSScheduler.defaultEase
                }
                // V1 had no schedule. Spread due dates so every saved word does not
                // come back in the same moment.
                word.dueDate = Self.migratedDueDate(lastSeen: word.lastSeen, hanzi: word.hanzi)
                word.intervalDays = 0
                word.repetitions = 0
            }

            let mistakes = try context.fetch(FetchDescriptor<Mistake>())
            for mistake in mistakes {
                if mistake.repeatCount < 1 {
                    mistake.repeatCount = 1
                }
                if mistake.relatedHanzi.isEmpty {
                    mistake.relatedHanzi = MistakeLinker.relatedHanzi(
                        text: mistake.text,
                        correction: mistake.correction
                    ).joined(separator: ",")
                }
                if mistake.pattern.isEmpty {
                    mistake.pattern = MistakeLinker.pattern(
                        text: mistake.text,
                        correction: mistake.correction
                    )
                }
            }
            try context.save()
        }
    )

    /// `lastSeen` plus a deterministic 0..<6 hour jitter from the hanzi.
    static func migratedDueDate(lastSeen: Date, hanzi: String) -> Date {
        lastSeen.addingTimeInterval(TimeInterval(migrationJitterSeconds(for: hanzi)))
    }

    static func migrationJitterSeconds(for hanzi: String) -> Int {
        var hash: UInt64 = 5381
        for scalar in hanzi.unicodeScalars {
            hash = ((hash << 5) &+ hash) &+ UInt64(scalar.value)
        }
        return Int(hash % UInt64(6 * 60 * 60))
    }
}

/// Builds the app and test containers with the versioned schema.
enum LaoshiStore {
    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: LaoshiSchemaV2.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        }
        return try ModelContainer(
            for: schema,
            migrationPlan: LaoshiMigrationPlan.self,
            configurations: configuration
        )
    }

    /// Opens the on-device store. If migration or load fails, moves the unreadable
    /// files aside with a timestamp and creates a fresh store so launch can continue.
    static func makeAppContainer() -> ModelContainer {
        do {
            return try makeContainer()
        } catch {
            let storeURL = defaultStoreURL
            quarantineStore(at: storeURL)
            log("Moved unreadable Laoshi store aside after open failure: \(error)")
            do {
                return try makeContainer()
            } catch {
                log("Fresh Laoshi store also failed to open: \(error). Using an in-memory store.")
                if let memory = try? makeContainer(inMemory: true) {
                    return memory
                }
                log("In-memory Laoshi store failed too.")
                // Last resort: an empty schema container still lets the UI launch.
                do {
                    return try ModelContainer(
                        for: Schema(versionedSchema: LaoshiSchemaV2.self),
                        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
                    )
                } catch {
                    log("Could not create any Laoshi store: \(error)")
                    preconditionFailure("Laoshi could not create even an in-memory store.")
                }
            }
        }
    }

    static var defaultStoreURL: URL {
        ModelConfiguration(schema: Schema(versionedSchema: LaoshiSchemaV2.self)).url
    }

    static func quarantineStore(at url: URL, now: Date = .now) {
        let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")
        let folder = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        for suffix in ["", "-shm", "-wal"] {
            let source = URL(fileURLWithPath: url.path + suffix)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let destination = folder.appending(path: "\(base)-unreadable-\(stamp)\(url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)")\(suffix)")
            try? FileManager.default.moveItem(at: source, to: destination)
        }
    }

    private static func log(_ message: String) {
        print("[LaoshiStore] \(message)")
    }
}
