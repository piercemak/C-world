// Emits synthetic lesson events for audit-birdbrain-learning.mjs. No profile I/O.
import Foundation

@main struct BirdBrainAudit {
    static func main() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let all = try decoder.decode(PerchCatalog.self, from: Data(contentsOf: URL(fileURLWithPath: "frontend/src/components/perch/catalog.json")))
        let atlas = try JSONDecoder().decode(PerchAtlas.self, from: Data(contentsOf: URL(fileURLWithPath: "frontend/public/perch/atlas.json")))
        let scenario = CommandLine.arguments[1]
        let regional = scenario != "global"
        let filter = PerchAtlas.Filter(region: regional ? "US-NY" : "", period: 3, habitat: scenario == "scrub" ? "Scrub" : "")
        let deck = regional ? atlas.selection(all, filter: filter, byEar: false) : all
        let songs = PerchCatalog(birds: deck.birds.filter { atlas.recordings[$0.id] != nil }, groups: deck.groups)
        for (profile, base) in [0.45,0.70,0.93,0.80].enumerated() {
            var sight = PerchProgress(), ear = PerchProgress()
            sight.localFilter = filter
            ear.localFilter = filter
            var seed = UInt32(339 + profile)
            var trouble = Set<String>()
            for day in 0..<90 {
                var lesson = PerchLesson(length: 10, photos: deck, sounds: songs, regional: regional)
                for slot in 0..<10 {
                    let now = Date(timeIntervalSince1970: Double(1772366400 + day*86400 + slot*15))
                    let audio = lesson.nextIsAudio
                    let state = audio ? ear : sight
                    let q = lesson.next(visual: sight, hearing: ear, now: now, atlas: atlas)!
                    let id = q.bird.id
                    let ids = q.options.map { $0.id }
                    let key = (audio ? "a" : "s") + id
                    if trouble.count < 5 { trouble.insert(key) }
                    let attempts = state.scores[id]?.total ?? 0
                    let probability = profile == 3 && trouble.contains(key) ? 0.1 :
                        min(0.98, base + min(0.2, Double(attempts)*0.04) - (audio ? 0.10 : 0))
                    seed = seed &* 1664525 &+ 1013904223
                    let hit = Double(seed)/4294967296 < probability
                    let choice = hit ? id : ids.first { $0 != id }!
                    let due = state.reviews?[id]?.due.timeIntervalSince1970 ?? 0
                    let level = state.difficulty(id).rawValue
                    print(profile, day, slot, audio ? 1 : 0, id, ids.joined(separator: ","), hit ? 1 : 0, due, level, separator: "\t")
                    if audio { ear.record(id, choice: choice, file: id, unsure: false, now: now) }
                    else { sight.record(id, choice: choice, file: q.photos[0].file, unsure: false, now: now) }
                    lesson.results.append(.init(bird: q.bird, heard: audio, choice: choice, improved: false, unsure: false))
                }
                for (index, progress) in [sight, ear].enumerated() {
                    let end = Date(timeIntervalSince1970: Double(1772366400 + day*86400 + 150))
                    let pending = (progress.reviews ?? [:]).values.map { end.timeIntervalSince($0.due) }.filter { $0 >= 0 }
                    print(profile, day, "end", index, pending.count, pending.max() ?? 0, separator: "\t")
                }
            }
        }
    }
}
