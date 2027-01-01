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
                // V1 had no schedule, so bring every saved word back from lastSeen.
                word.dueDate = word.lastSeen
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
}
