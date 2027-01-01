import Foundation
import SwiftData
import Testing
@testable import Laoshi

struct SchemaMigrationTests {
    @Test func migratesCurrentSchemaAndKeepsWordsAndMistakes() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "laoshi-migration-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let storeURL = directory.appending(path: "Laoshi.store")
        let lastSeen = Date(timeIntervalSince1970: 1_700_000_000)

        do {
            let v1Schema = Schema(versionedSchema: LaoshiSchemaV1.self)
            let v1 = try ModelContainer(
                for: v1Schema,
                configurations: ModelConfiguration(schema: v1Schema, url: storeURL)
            )
            let context = ModelContext(v1)
            context.insert(
                LaoshiSchemaV1.KnownWord(
                    hanzi: "你好",
                    pinyin: "nǐ hǎo",
                    english: "hello",
                    timesSeen: 3,
                    timesCorrect: 2,
                    lastSeen: lastSeen
                )
            )
            context.insert(
                LaoshiSchemaV1.Mistake(text: "我是好", correction: "我很好", date: lastSeen)
            )
            try context.save()
        }

        let v2 = try LaoshiStore.makeContainer(url: storeURL)
        let context = ModelContext(v2)

        let words = try context.fetch(FetchDescriptor<KnownWord>())
        #expect(words.count == 1)
        #expect(words.first?.hanzi == "你好")
        #expect(words.first?.pinyin == "nǐ hǎo")
        #expect(words.first?.english == "hello")
        #expect(words.first?.timesSeen == 3)
        #expect(words.first?.timesCorrect == 2)
        #expect(words.first?.ease == SRSScheduler.defaultEase)
        #expect(words.first?.lapses == 0)
        #expect(words.first?.repetitions == 0)
        #expect(words.first?.dueDate == LaoshiMigrationPlan.migratedDueDate(lastSeen: lastSeen, hanzi: "你好"))
        #expect(words.first?.dueDate != lastSeen || LaoshiMigrationPlan.migrationJitterSeconds(for: "你好") == 0)

        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.count == 1)
        #expect(mistakes.first?.text == "我是好")
        #expect(mistakes.first?.correction == "我很好")
        #expect(mistakes.first?.repeatCount == 1)
        #expect(mistakes.first?.resolved == false)
        #expect(mistakes.first?.pattern == "shi-with-adjective")

        context.insert(ConversationSession(title: "After migration"))
        try context.save()
        let sessions = try context.fetch(FetchDescriptor<ConversationSession>())
        #expect(sessions.count == 1)
    }

    @Test func migratesAnUnversionedCurrentStore() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "laoshi-unversioned-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let storeURL = directory.appending(path: "Laoshi.store")
        do {
            let schema = Schema([LaoshiSchemaV1.KnownWord.self, LaoshiSchemaV1.Mistake.self])
            let old = try ModelContainer(
                for: schema,
                configurations: ModelConfiguration(schema: schema, url: storeURL)
            )
            let context = ModelContext(old)
            context.insert(
                LaoshiSchemaV1.KnownWord(hanzi: "忙", pinyin: "máng", english: "busy", timesSeen: 1)
            )
            context.insert(LaoshiSchemaV1.Mistake(text: "我是忙", correction: "我很忙"))
            try context.save()
        }

        let v2 = try LaoshiStore.makeContainer(url: storeURL)
        let context = ModelContext(v2)
        let words = try context.fetch(FetchDescriptor<KnownWord>())
        #expect(words.first?.hanzi == "忙")
        #expect(words.first?.ease == SRSScheduler.defaultEase)
        let mistakes = try context.fetch(FetchDescriptor<Mistake>())
        #expect(mistakes.first?.correction == "我很忙")
        #expect(mistakes.first?.repeatCount == 1)
    }

    @Test func migratedWordsDoNotAllShareOneDueDate() {
        let lastSeen = Date(timeIntervalSince1970: 1_700_000_000)
        let hello = LaoshiMigrationPlan.migratedDueDate(lastSeen: lastSeen, hanzi: "你好")
        let busy = LaoshiMigrationPlan.migratedDueDate(lastSeen: lastSeen, hanzi: "忙")
        #expect(hello != busy)
        #expect(hello >= lastSeen)
        #expect(busy >= lastSeen)
        #expect(hello.timeIntervalSince(lastSeen) < 6 * 60 * 60)
        #expect(busy.timeIntervalSince(lastSeen) < 6 * 60 * 60)
    }
}
