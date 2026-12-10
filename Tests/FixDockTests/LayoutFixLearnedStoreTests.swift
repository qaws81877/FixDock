// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

// layoutfix-store-guard: phase 3 proof of docs/typo-switch.md 5.8. A learned-words
// file the store cannot read whole is never written: after every mutator its
// SHA-256, modification time and inode are what they were.

import CryptoKit
import Foundation
import XCTest
@testable import FixDock

private struct Fingerprint: Equatable {
    let sha: String
    let modified: timespec_pair
    let inode: UInt64
    struct timespec_pair: Equatable { let seconds: Int; let nanoseconds: Int }
}
private func fingerprint(_ url: URL) -> Fingerprint? {
    var info = stat()
    guard lstat(url.path, &info) == 0 else { return nil }
    let data = (try? Data(contentsOf: url)) ?? Data()
    return Fingerprint(sha: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                       modified: .init(seconds: info.st_mtimespec.tv_sec, nanoseconds: info.st_mtimespec.tv_nsec),
                       inode: UInt64(info.st_ino))
}

private let word = LearnedKey(keys: "dkssud", source: .latin)
private let mutators: [(String, (inout LayoutFixLearnedRecords) -> Void)] = [
    ("countRevert", { $0.countRevert(word, now: Date()) }),
    ("countRevert past the limit", { records in
        for index in 0...LayoutFixLearnedRecords.limit { records.countRevert(LearnedKey(keys: "w\(index)", source: .latin), now: Date()) }
    }),
    ("forget", { $0.forget(word) }),
    ("forgetAll", { $0.forgetAll() }),
    ("add", { $0.add(LayoutFixWord(text: "fixdock", kind: .alwaysFix)) }),
    ("remove", { $0.remove(LayoutFixWord(text: "fixdock", kind: .alwaysFix)) }),
    ("replaceWords", { $0.replaceWords(with: [LayoutFixWord(text: "dkdk", kind: .neverChange)]) }),
]

final class LayoutFixLearnedStoreTests: XCTestCase {
    private var scratch: URL!

    override func setUp() {
        super.setUp()
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("layoutfix-store-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
        super.tearDown()
    }

    func testUnreadableFileRefusesMutators() {
    guarded("corrupt") { try! Data("{\"version\":1,\"entries\":[{\"keys\":".utf8).write(to: $0) }
    guarded("not-json") { try! Data([0xFF, 0x00, 0x13, 0x37]).write(to: $0) }
    guarded("newer") { try! Data("{\"version\":3,\"entries\":[],\"future\":true}".utf8).write(to: $0) }
    guarded("bad-word-kind") { try! Data("{\"version\":2,\"entries\":[],\"words\":[{\"text\":\"a\",\"kind\":\"sometimes\"}]}".utf8).write(to: $0) }
    guarded("bad-word-text") { try! Data("{\"version\":2,\"entries\":[],\"words\":[{\"text\":7,\"kind\":\"alwaysFix\"}]}".utf8).write(to: $0) }
    guarded("newer-other-shape") { try! Data("{\"version\":7,\"words\":{\"a\":1}}".utf8).write(to: $0) }
    guarded("wrong-entries") { try! Data("{\"version\":1,\"entries\":[{\"keys\":1}]}".utf8).write(to: $0) }
    guarded("version-zero") { try! Data("{\"version\":0,\"entries\":[]}".utf8).write(to: $0) }
    guarded("oversize") { try! Data(count: (1 << 20) + 1).write(to: $0) }
    guarded("folder") { try! FileManager.default.createDirectory(at: $0, withIntermediateDirectories: false) }
    guarded("symlink") { url in
        let target = scratch.appendingPathComponent("linked-target.json")
        try! Data("{\"version\":1,\"entries\":[]}".utf8).write(to: target)
        try? FileManager.default.removeItem(at: url)
        try! FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
    }
    do {
        let store = LayoutFixLearnedStore(fileURL: nil)
        expect(store.state == .unavailable("no container") && !store.mutate { $0.forgetAll() }, "no container: unavailable, mutate refused")
    }
    }

    func testWorkingPath() {
    do {
        let url = scratch.appendingPathComponent("fresh").appendingPathComponent(LayoutFixLearnedStore.fileName)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        let store = LayoutFixLearnedStore(fileURL: url)
        var startsEmpty = false
        if case .ready(let records) = store.state { startsEmpty = records.entries.isEmpty }
        expect(startsEmpty && fingerprint(url) == nil, "absent file: ready and empty, nothing created by reading")
        store.mutate { $0.forgetAll() }
        expect(fingerprint(url) == nil, "a change that changes nothing writes nothing")
        for _ in 0..<2 { store.mutate { $0.countRevert(word, now: Date(timeIntervalSince1970: 1_800_000_000)) } }
        var learned: Set<LearnedKey> = []
        if case .ready(let records) = store.state { learned = records.learned(threshold: 3) }
        expect(learned.isEmpty, "two undos: not learned yet")
        store.mutate { $0.countRevert(word, now: Date(timeIntervalSince1970: 1_800_000_001)) }
        let reread = LayoutFixLearnedStore(fileURL: url)
        if case .ready(let records) = reread.state { learned = records.learned(threshold: 3) }
        expect(learned == [word] && reread.state == store.state, "three undos: learned, and a fresh store reads the same from disk")
        var mode = stat()
        lstat(url.path, &mode)
        expect(mode.st_mode & 0o777 == 0o600, "the file is owner-only (\(String(mode.st_mode & 0o777, radix: 8)))")
        let other = LearnedKey(keys: "dkssud", source: .hangul2)
        // Learned (three undos), so the next launch keeps it.
        reread.mutate { $0.countRevert(other, now: Date(), times: 3) }
        reread.mutate { $0.forget(word) }
        if case .ready(let records) = LayoutFixLearnedStore(fileURL: url).state {
            expect(records.entries.count == 1 && records.entries[0].source == .hangul2, "forget removes one entry; the same keys in the other source are their own entry")
        } else { expect(false, "reread after forget") }
        reread.mutate { records in
            // w0 is the oldest entry but was undone three times; w1 is the oldest undone once.
            for _ in 0..<3 { records.countRevert(LearnedKey(keys: "w0", source: .latin), now: Date(timeIntervalSince1970: 0)) }
            for index in 1..<(LayoutFixLearnedRecords.limit + 50) {
                records.countRevert(LearnedKey(keys: "w\(index)", source: .latin), now: Date(timeIntervalSince1970: Double(index)))
            }
        }
        // Read from the store itself: a fresh store would drop the single undos
        // at launch (the migration), which the cases above cover.
        if case .ready(let records) = reread.state {
            expect(records.entries.count == LayoutFixLearnedRecords.limit
                    && records.entries.contains { $0.keys == "w0" } && !records.entries.contains { $0.keys == "w1" },
                   "the limit holds at \(LayoutFixLearnedRecords.limit); the entry undone most stays, the oldest single undo goes")
        } else { expect(false, "reread after the limit") }
        reread.mutate { $0.forgetAll() }
        if case .ready(let records) = LayoutFixLearnedStore(fileURL: url).state {
            expect(records.entries.isEmpty && fingerprint(url) != nil, "forgetAll empties the list and keeps the file")
        } else { expect(false, "reread after forgetAll") }
    }

    }

    func testVersionOneUpgrade() {
    do {
        let url = scratch.appendingPathComponent("v1").appendingPathComponent(LayoutFixLearnedStore.fileName)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("{\"version\":1,\"entries\":[{\"keys\":\"dkssud\",\"source\":\"latin\",\"reverts\":3,\"updatedAt\":0}]}".utf8).write(to: url)
        let store = LayoutFixLearnedStore(fileURL: url)
        var read = false
        if case .ready(let records) = store.state { read = records.entries.count == 1 && records.words.isEmpty }
        expect(read, "version 1: ready, its entry read, no words")
        let added = [LayoutFixWord(text: "fixdock", kind: .alwaysFix), LayoutFixWord(text: "주말", kind: .alwaysFix),
                     LayoutFixWord(text: "dkdk", kind: .neverChange)]
        for word in added { store.mutate { $0.add(word) } }
        store.mutate { $0.add(added[0]) }
        let header = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any]
        let reread = LayoutFixLearnedStore(fileURL: url)
        if case .ready(let records) = reread.state {
            expect(header?["version"] as? Int == 2 && records.entries.count == 1 && records.entries[0].keys == "dkssud"
                       && records.words == added,
                   "an added word writes version 2, keeps the learned entry, and reads back in order, once each")
        } else { expect(false, "reread after adding words") }
        reread.mutate { $0.remove(added[1]) }
        reread.mutate { $0.replaceWords(with: [added[2], LayoutFixWord(text: "DKDK", kind: .alwaysFix), LayoutFixWord(text: "a b", kind: .alwaysFix),
                                               LayoutFixWord(text: "qaws", kind: .alwaysFix)]) }
        if case .ready(let records) = LayoutFixLearnedStore(fileURL: url).state {
            expect(records.words == [added[2], LayoutFixWord(text: "qaws", kind: .alwaysFix)] && records.entries.count == 1,
                   "replaceWords keeps only words the list could take (no duplicate keys, no spaces); the learned entry stays")
        } else { expect(false, "reread after replaceWords") }
        reread.mutate { $0.forgetAll() }
        if case .ready(let records) = LayoutFixLearnedStore(fileURL: url).state {
            expect(records.entries.isEmpty && records.words.count == 2, "forgetting the learned words leaves the added ones")
        } else { expect(false, "reread after forgetAll with words") }
    }

    }

    func testUnavailableBelowThreshold() {
    guarded("newer-low") { try! Data("{\"version\":3,\"entries\":[{\"keys\":\"a\",\"source\":\"latin\",\"reverts\":1,\"updatedAt\":0}]}".utf8).write(to: $0) }
    guarded("bad-word-low") { try! Data("{\"version\":2,\"entries\":[{\"keys\":\"a\",\"source\":\"latin\",\"reverts\":1,\"updatedAt\":0}],\"words\":[{\"text\":\"a\",\"kind\":\"sometimes\"}]}".utf8).write(to: $0) }
    }

    func testMigration() {
    do {
        let url = scratch.appendingPathComponent("migrate-v2").appendingPathComponent(LayoutFixLearnedStore.fileName)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("{\"version\":2,\"entries\":[{\"keys\":\"c1\",\"source\":\"latin\",\"reverts\":1,\"updatedAt\":0},{\"keys\":\"c2\",\"source\":\"hangul2\",\"reverts\":2,\"updatedAt\":0},{\"keys\":\"c3\",\"source\":\"latin\",\"reverts\":3,\"updatedAt\":0}],\"words\":[{\"text\":\"fixdock\",\"kind\":\"alwaysFix\"}]}".utf8).write(to: url)
        _ = LayoutFixLearnedStore(fileURL: url)
        let entries = diskEntries(url) ?? []
        let words = (diskObject(url)?["words"] as? [[String: Any]]) ?? []
        expect(entries.count == 1 && entries.first?["keys"] as? String == "c3" && words.count == 1,
               "migration: on disk, entries undone once or twice are gone; the learned entry and the added word stay")
    }
    do {
        let url = scratch.appendingPathComponent("migrate-v1").appendingPathComponent(LayoutFixLearnedStore.fileName)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("{\"version\":1,\"entries\":[{\"keys\":\"dkssud\",\"source\":\"latin\",\"reverts\":1,\"updatedAt\":0}]}".utf8).write(to: url)
        _ = LayoutFixLearnedStore(fileURL: url)
        expect(diskEntries(url)?.isEmpty == true && diskObject(url)?["version"] as? Int == 2,
               "migration: a version 1 file with one undo is rewritten as version 2 with no entries")
    }
    do {
        let url = scratch.appendingPathComponent("migrate-clean").appendingPathComponent(LayoutFixLearnedStore.fileName)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("{\"version\":1,\"entries\":[{\"keys\":\"dkssud\",\"source\":\"latin\",\"reverts\":3,\"updatedAt\":0}]}".utf8).write(to: url)
        let before = fingerprint(url)
        _ = LayoutFixLearnedStore(fileURL: url)
        expect(before != nil && fingerprint(url) == before, "migration: a file with nothing to drop is not rewritten")
    }

    }

    func testMemoryOnlyCounts() {
    do {
        let url = scratch.appendingPathComponent("memory").appendingPathComponent(LayoutFixLearnedStore.fileName)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        let store = LayoutFixLearnedStore(fileURL: url)
        for _ in 0..<2 { store.countRevert(word, now: Date()) }
        expect(fingerprint(url) == nil, "two undos through the store: counted in memory, no file written")
        store.countRevert(word, now: Date())
        expect(diskEntries(url)?.count == 1 && diskEntries(url)?.first?["reverts"] as? Int == 3,
               "the third undo writes the word once, with its count of 3")
        var learned: Set<LearnedKey> = []
        if case .ready(let records) = LayoutFixLearnedStore(fileURL: url).state { learned = records.learned(threshold: 3) }
        expect(learned == [word], "a fresh store reads it back as learned")
        store.countRevert(word, now: Date())
        expect(diskEntries(url)?.first?["reverts"] as? Int == 4, "a learned word counts on in the file")
        let other = LearnedKey(keys: "rjdi", source: .latin)
        for _ in 0..<2 { store.countRevert(other, now: Date()) }
        store.forget(other)
        store.countRevert(other, now: Date())
        expect(diskEntries(url)?.count == 1, "forget clears a word's count in memory too")
        let relaunched = LayoutFixLearnedStore(fileURL: url)
        for _ in 0..<2 { relaunched.countRevert(other, now: Date()) }
        expect(diskEntries(url)?.count == 1, "counts in memory are gone after a relaunch (1 + 2 undos across launches: not written)")
        store.countRevert(other, now: Date())
        relaunched.forgetAll()
        relaunched.countRevert(other, now: Date())
        expect(diskEntries(url)?.isEmpty == true, "forgetAll clears the file and the counts in memory")
    }
    do {
        let url = scratch.appendingPathComponent("memory-unavailable-\(LayoutFixLearnedStore.fileName)")
        try! Data("{\"version\":9}".utf8).write(to: url)
        let before = fingerprint(url)
        let store = LayoutFixLearnedStore(fileURL: url)
        for _ in 0..<5 { store.countRevert(word, now: Date()) }
        store.forget(word)
        store.forgetAll()
        expect(fingerprint(url) == before, "an unavailable file stays untouched through countRevert, forget and forgetAll")
    }
    }


    private func guarded(_ name: String, make: (URL) -> Void) {
        let url = scratch.appendingPathComponent("\(name)-\(LayoutFixLearnedStore.fileName)")
        try? FileManager.default.removeItem(at: url)
        make(url)
        let before = fingerprint(url)
        let store = LayoutFixLearnedStore(fileURL: url)
        var unavailable = false
        if case .unavailable = store.state { unavailable = true }
        var refused = true
        for (_, mutator) in mutators { if store.mutate(mutator) { refused = false } }
        let listing = ((try? FileManager.default.contentsOfDirectory(atPath: scratch.path)) ?? []).filter { $0.contains(name) }
        expect(unavailable && refused && before != nil && fingerprint(url) == before && listing.count == 1,
               "\(name): unavailable (\(store.state)), all \(mutators.count) mutators refused, file untouched, no sibling file")
    }
}

private func diskEntries(_ url: URL) -> [[String: Any]]? {
    ((try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any])?["entries"] as? [[String: Any]]
}

private func diskObject(_ url: URL) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any]
}
