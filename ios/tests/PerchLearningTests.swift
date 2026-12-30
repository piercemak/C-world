// Run from the repository root with ios/tests/test-perch.sh
import Foundation

@main struct PerchLearningTests {
    static func testAtlas(_ deck: PerchCatalog, url: URL) throws {
        for n in [0, 1, 12, 13, 40, 800] {
            let last = PerchResultsPage(total: n, requested: 999)
            let results = (0..<last.count).flatMap { PerchResultsPage(total: n, requested: $0).range }
            precondition(results == Array(0..<n) && last.range.upperBound == n)
            precondition(PerchResultsPage(total: n, requested: -1).index == 0)
        }
        for lat in [-90, -85, 0, 45, 85, 90] {
            for lon in [-180, -179, 0, 179, 180] {
                for half in [0.007, 0.2, 0.78] {
                    let patches = PerchMapPatch.visible(longitude: Double(lon) * .pi / 180,
                                                        latitude: Double(lat) * .pi / 180,
                                                        halfHeight: half, aspect: 1.6)
                    precondition(!patches.isEmpty)
                    for patch in patches {
                        precondition(!patch.x.isEmpty && !patch.y.isEmpty)
                        precondition(patch.x.lowerBound >= 0 && patch.x.upperBound <= PerchMapPatch.columns)
                        precondition(patch.y.lowerBound >= 0 && patch.y.upperBound <= PerchMapPatch.rows)
                    }
                    if abs(lat) == 90 { precondition(patches[0].x.count == PerchMapPatch.columns) }
                    if abs(lon) == 180 && lat == 0 && half < 0.3 { precondition(patches.count == 2) }
                }
            }
        }
        let atlas = try JSONDecoder().decode(PerchAtlas.self, from: Data(contentsOf: url))
        let nj = PerchAtlas.Filter(region: "US-NJ", period: 12)
        let winter = atlas.selection(deck, filter: nj, byEar: false)
        var local = PerchProgress()
        local.localFilter = nj
        let focusNJ = PerchCatalog.regionalFocus(winter.birds, progress: local)
        let njIDs = Set(focusNJ.map(\.id))
        precondition(njIDs.count == (winter.birds.count+3)/4 && !njIDs.contains("dovekie"))
        precondition(winter.birds.contains { $0.id == "dovekie" })
        precondition(atlas.recommendations(winter, filter: nj, history: local).allSatisfy { njIDs.contains($0.id) })
        local.scores["outside"] = .init(correct: 3, total: 3)
        let njLesson = PerchLesson(length: 10, photos: winter, sounds: winter, regional: true)
        for _ in 0..<8 {
            let q = winter.question(local, previous: nil, regional: true, atlas: atlas)!
            precondition(njIDs.contains(q.bird.id) && q.options.allSatisfy { njIDs.contains($0.id) })
            let first = njLesson.next(visual: local, hearing: .init(), atlas: atlas)!
            precondition(first.options.allSatisfy { njIDs.contains($0.id) })
        }
        local.record("dovekie", choice: "wrong", file: "test", unsure: false, now: Date().addingTimeInterval(-864000))
        precondition(winter.question(local, previous: nil, regional: true, atlas: atlas)?.bird.id == "dovekie")
        local.scores[winter.birds[0].id] = .init(correct: 0, total: 30)
        precondition(PerchCatalog.regionalFocus(winter.birds, progress: local).count == njIDs.count+2)
        for bird in winter.birds.prefix((winter.birds.count+1)/2) {
            local.scores[bird.id] = .init(correct: 1, total: 1)
        }
        precondition(PerchCatalog.regionalFocus(winter.birds, progress: local).count == winter.birds.count)
        let clips = deck.birds.filter { atlas.recordings[$0.id]?.focus != nil }
        let focus = atlas.recordings[clips[0].id]!.focus!
        precondition(focus.similarity(focus) == 20)
        let low = PerchAtlas.Focus(start: 0, end: 1, low: 1000, high: 1700, activity: 45)
        let high = PerchAtlas.Focus(start: 0, end: 1, low: 2300, high: 2600, activity: 45)
        precondition(low.drill(high)?.answer == "B" && high.drill(low)?.answer == "A")
        precondition(low.drill(low) == nil)
        let playable = atlas.playableAtlas()
        let held = ["iNaturalist sound 1266073","iNaturalist sound 1585893","iNaturalist sound 2259601"]
        precondition(playable.recordings.keys.allSatisfy { id in playable.tracks(id).allSatisfy { !held.contains($0.title) } })
        precondition(FieldGuide.sightHints(clips[0], options: clips, mistakes: [clips[1].id:2]).last == clips[0].fieldCue)
        for continent in ["Africa", "Asia", "Oceania"] {
            let countries = Set(atlas.continents?[continent] ?? [])
            precondition(countries.count >= 2)
            for m in [3,6,9,12] {
                let expected = Set(atlas.regions.filter { countries.contains($0.country) }.flatMap { $0.periods[String(m)] ?? [] })
                let filter = PerchAtlas.Filter(region: continent, period: m)
                let practice = playable.selection(deck, filter: filter, byEar: true)
                precondition(Set(practice.birds.map(\.id)) == Set(expected.filter { playable.recordings[$0] != nil }))
            }
        }
        var past = PerchProgress()
        past.confusions = [clips[1].id: [clips[0].id: 1]]
        precondition(atlas.comparison(for: clips[0], in: clips, progress: past)?.id == clips[1].id)
        let area = atlas.regions.first { Set($0.periods["3"]!).subtracting($0.periods["12"]!).count > 0 }!
        let springFilter = PerchAtlas.Filter(region: area.id, period: 3)
        let scoped = atlas.selection(deck, filter: springFilter, byEar: false)
        let arrivals = atlas.seasonalAdditions(scoped, filter: springFilter)!.birds
        let picked = atlas.regionalTarget(scoped.birds, filter: springFilter, history: past, count: 3, now: Date())!
        precondition(arrivals.contains { $0.id == picked.id })
        past.scores[picked.id] = .init(correct: 0, total: 1)
        let picks = atlas.recommendations(scoped, filter: springFilter, history: past)
        precondition(picks.count <= 3 && !picks.contains { $0.id == picked.id })
        let map = url.deletingLastPathComponent().appendingPathComponent("globe.json")
        let lands = try JSONDecoder().decode([PerchGlobeFrame.Land].self, from: Data(contentsOf: map))
        for region in atlas.regions {
            let land = lands.first { $0.id == region.id }!
            for aspect in [0.8, 1.5, 2.6, 3.8] {
                let frame = PerchGlobeFrame.fit(land, aspect: aspect)!
                for point in land.rings.joined() {
                    let p = frame.project(point)
                    let half = (frame.distance - p.z) * PerchGlobeFrame.slope
                    precondition(p.z * frame.distance > 1 && abs(p.y) < half * 0.83 && abs(p.x) < half * aspect * 0.83, region.id)
                }
            }
        }
        let ids = Set(deck.birds.map(\.id))
        let europe = Set(atlas.continents?["Europe"] ?? [])
        precondition(europe.count >= 16)
        for season in ["3", "6", "9", "12"] {
            let local = atlas.regions.filter { europe.contains($0.id) }.flatMap { $0.periods[season] ?? [] }
            precondition(Set(local) == Set(atlas.continentalLists?["Europe"]?[season] ?? []))
        }
        let rankedBirds = Array(deck.birds.prefix(100))
        let last = PerchCatalog.regionalPick(rankedBirds, progress: PerchProgress(), now: Date(), clock: 0, random: { 0.99999 })
        precondition(last?.id == rankedBirds.last?.id)
        let manifest = url.deletingLastPathComponent().appendingPathComponent("media-v1.json")
        let hashes = try JSONDecoder().decode([String:String].self, from: Data(contentsOf: manifest))
        for photo in deck.birds.flatMap(\.photos) {
            precondition(hashes["photos/" + photo.file]?.count == 64)
        }
        precondition(Set(atlas.habitats.keys) == ids)
        precondition(Set((atlas.taxonomy ?? [:]).keys) == ids)
        precondition(Set((atlas.continents ?? [:]).values.flatMap { $0 }) == Set(atlas.countries.map(\.id)))
        var collection = try JSONDecoder().decode(PerchProgress.self, from: JSONEncoder().encode(PerchProgress()))
        precondition(collection.favorites == nil && collection.collectionRank("song-sparrow") == "Undiscovered")
        collection.favorites = ["song-sparrow"]
        collection.record("song-sparrow", choice: "song-sparrow", file: "photo", unsure: false)
        let saved = try JSONDecoder().decode(PerchProgress.self, from: JSONEncoder().encode(collection))
        precondition(saved.favorites == collection.favorites && saved.collectionRank("song-sparrow") == "Discovered")
        precondition(Set(atlas.regions.map(\.id)).count == atlas.regions.count)
        precondition(atlas.regions.filter { $0.country == "US" }.count >= 51)
        precondition(atlas.recordings.count >= 2)
        let highlights = atlas.recordings.keys.flatMap { atlas.tracks($0) }.compactMap { $0.focus }
        precondition(highlights.count >= 579)
        for cue in highlights {
            precondition(cue.start >= 0 && (0.15...2).contains(cue.end - cue.start))
            precondition(cue.low > 0 && cue.low <= cue.high && (0...100).contains(cue.activity))
            precondition(!cue.hint.isEmpty && !cue.compare(cue).isEmpty)
        }
        let audioHashes = hashes.filter { $0.key.hasPrefix("clips/") }.values
        precondition(Set(audioHashes).count == audioHashes.count)
        for (id, recording) in atlas.recordings {
            let file = "clips/" + (recording.file ?? id) + ".m4a"
            precondition(ids.contains(id) && hashes[file]?.count == 64)
            precondition(!recording.artist.isEmpty && recording.source.scheme == "https" && recording.terms.scheme == "https")
        }
        let first = deck.birds[0], due = deck.birds[1]
        var preview = PerchProgress()
        preview.record(due.id, choice: first.id, file: due.photos[0].file, unsure: false)
        for bird in deck.birds[2...3] {
            preview.record(bird.id, choice: bird.id, file: bird.photos[0].file, unsure: false)
        }
        let queued = deck.question(preview, previous: first.id, anticipatingAnswer: true)!
        precondition(!queued.review && queued.bird.id != due.id && preview.count == 3)
        precondition(preview.scores[first.id] == nil)
        do {
            let now = Date()
            var learner = PerchProgress()
            let small = Array(deck.birds.prefix(7))
            for (i,b) in small.prefix(5).enumerated() {
                learner.record(b.id, choice: "wrong", file: "a", unsure: false,
                               now: now.addingTimeInterval(i == 0 ? -4*86400 : -86400))
            }
            func scheduled(_ n: Int) -> [String] {
                PerchCatalog.rotation(small, learner, now: now, count: n, lesson: true).map(\.id)
            }
            precondition(scheduled(5) == [small[0].id])
            precondition(Set(scheduled(7)) == Set(small.suffix(2).map(\.id)))
            learner.record(small[0].id, choice: "wrong", file: "b", unsure: false,
                           now: now.addingTimeInterval(-3*86400))
            precondition(!scheduled(6).contains(small[0].id))
            precondition(learner.isDue(small[0].id, now: now))
            precondition(scheduled(36) == [small[0].id])
            var skilled = PerchProgress()
            skilled.scores[first.id] = .init(correct: 27, total: 30)
            precondition(skilled.difficulty(due.id) == .intermediate && skilled.mastery(due.id) == .unseen)
            skilled.easy = true
            precondition(skilled.difficulty(due.id) == .beginner)
        }
        let single = PerchCatalog(birds: [first], groups: deck.groups)
        precondition(single.question(preview, previous: first.id, anticipatingAnswer: true) == nil)
        let filter = PerchAtlas.Filter()
        let soundDeck = atlas.selection(deck, filter: .init(), byEar: true)
        let silent = PerchCatalog(birds: [], groups: [])
        for length in [10, 15, 20] {
            var lesson = PerchLesson(length: length, photos: deck, sounds: soundDeck)
            var visual = PerchProgress(), ear = PerchProgress()
            var first = "", confused = ""
            for i in 0..<length {
                let heard = lesson.nextIsAudio
                precondition(heard == (i % 3 == 2))
                let q = lesson.next(visual: visual, hearing: ear)!
                let id = q.bird.id
                precondition(!lesson.results.suffix(3).contains { $0.bird.id == id })
                if i == 0 {
                    first = id
                    confused = q.options.first { $0.id != id }!.id
                    precondition(q.options.count == 3)
                }
                if i > 0 && !heard { precondition(id != first && !q.review) }
                let choice = i == 0 ? confused : id
                if heard {
                    precondition(q.options.allSatisfy { atlas.recordings[$0.id] != nil })
                    ear.record(id, choice: choice, file: id, unsure: false)
                } else {
                    visual.record(id, choice: choice, file: q.photos[0].file, unsure: false)
                }
                lesson.results.append(.init(bird: q.bird, heard: heard, choice: choice, improved: false, unsure: false))
            }
            precondition(lesson.complete && lesson.next(visual: visual, hearing: ear) == nil)
            precondition(ear.count == length / 3 && visual.count + ear.count == length)
            var noAudio = PerchLesson(length: length, photos: deck, sounds: silent)
            noAudio.results = Array(lesson.results.prefix(2))
            precondition(!noAudio.nextIsAudio)
        }
        precondition(atlas.recordings.count >= 200)
        for (id, tracks) in atlas.alternates ?? [:] {
            precondition(atlas.tracks(id).count == tracks.count + 1)
            for clip in tracks {
                let file = ("clips/\(clip.file!).m4a")
                precondition(hashes[file]?.count == 64)
                precondition(clip.source != atlas.recordings[id]?.source)
            }
        }
        for month in 1...12 {
            let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: month, day: 15))!
            precondition(filter.month(at: date) == [12,12,3,3,3,6,6,6,9,9,9,12][month-1])
        }
        for region in atlas.regions {
            precondition(abs(region.latitude) <= 90 && abs(region.longitude) <= 180)
            for month in [3,6,9,12] {
                let regional = PerchAtlas.Filter(region: region.id, period: month)
                let ranked = region.periods[String(month)]!
                precondition(ranked.count >= 2 && Set(ranked).isSubset(of: ids))
                let local = atlas.selection(deck, filter: regional, byEar: false)
                precondition(local.birds.map(\.id) == ranked)
                let ear = atlas.selection(deck, filter: regional, byEar: true)
                precondition(ear.birds.map(\.id) == ranked.filter { atlas.recordings[$0] != nil })
                let prior = Set(region.periods[String(month == 3 ? 12 : month - 3)]!)
                for filtered in [local, ear] {
                    let additions = atlas.seasonalAdditions(filtered, filter: regional)!
                    precondition(additions.birds.map(\.id) == filtered.birds.map(\.id).filter { !prior.contains($0) })
                }
                if ear.birds.count > 1 {
                    let q = ear.question(.init(), previous: nil)!
                    precondition(q.options.count >= 2 && q.options.allSatisfy { atlas.recordings[$0.id] != nil })
                }
            }
        }
        var visual = PerchProgress()
        visual.localFilter = .init(region: "US-NY", period: 6, habitat: "Forest")
        let summer = atlas.selection(deck, filter: visual.localFilter!, byEar: false)
        precondition(!summer.birds.isEmpty && summer.birds.allSatisfy { atlas.habitats[$0.id]!.contains("Forest") })
        let restored = try JSONDecoder().decode(PerchProgress.self, from: JSONEncoder().encode(visual))
        precondition(restored.localFilter?.region == "US-NY")
        var hearing = PerchProgress()
        let sound = atlas.recordings.keys.first!
        hearing.record(sound, choice: sound, file: sound, unsure: false)
        precondition(hearing.unlocked(sound) && !visual.unlocked(sound))
        print("Verified \(atlas.regions.count) regions across four seasons and \(atlas.recordings.count) recordings")
    }

    static func main() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let deck = try decoder.decode(PerchCatalog.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().appendingPathComponent("birdingTrail.json")
        let trail = BirdingTrail(try decoder.decode([BirdingTrail.Habitat].self, from: Data(contentsOf: url)))
        var student = PerchProgress()
        precondition(trail.steps.count == 18 && trail.lesson(1, deck: deck, record: student) == nil)
        var introduced = Set<String>()
        for step in trail.steps {
            let course = trail.lesson(step.index, deck: deck, record: student)!
            precondition(!course.trailReplay)
            let expected: BirdingTrail.Destination = step.index + 1 == trail.steps.count ? .finish : step.stage == 2 ? .unit : .lesson
            precondition(trail.destination(step, correct: step.goal, total: step.count, previouslyPassed: false) == expected)
            precondition(trail.destination(step, correct: step.count, total: step.count, previouslyPassed: false) == expected)
            precondition(trail.destination(step, correct: step.goal - 1, total: step.count, previouslyPassed: false) == .retry)
            precondition(trail.destination(step, correct: step.goal, total: step.count - 1, previouslyPassed: false) == .retry)
            precondition(course.trailQuestions.count == step.count && !course.nextIsAudio)
            precondition(Set(course.trailQuestions.map { $0.bird.id }).count == step.count)
            for item in course.trailQuestions {
                precondition(item.challenge == nil && !item.photos.isEmpty)
                precondition(Set(item.options.map { FieldGuide.taxon($0.id) }).count == 4)
                precondition(item.options.contains { $0.id == item.bird.id })
                if step.stage == 2 { precondition(introduced.contains(item.bird.id)) }
                else { introduced.insert(item.bird.id) }
            }
            step.finish(&student, correct: step.goal, total: step.count - 1)
            step.finish(&student, correct: step.goal - 1, total: step.count)
            precondition(trail.current(student) == step.index)
            let previous = student
            step.finish(&student, correct: step.goal, total: step.count)
            let replay = trail.lesson(step.index, deck: deck, record: student)!
            precondition(replay.trailReplay)
            precondition(trail.destination(step, correct: 1, total: step.count, previouslyPassed: replay.trailReplay) == .replay)
            precondition(student.unacknowledgedFacts(base: previous, response: previous) == [step.key: step.goal])
            precondition(student.unacknowledgedFacts(base: previous, response: student).isEmpty)
            precondition(student.unacknowledgedFacts(base: student, response: .init()).isEmpty)
            step.finish(&student, correct: 1, total: step.count)
            precondition(trail.current(student) == step.index + 1 && step.best(student) == step.goal)
        }
        precondition(introduced.count == 48)
        let first = trail.habitats[0].birds
        for id in first.prefix(6) { student.scores[id] = .init(correct: 3, total: 3) }
        let check = trail.targets(trail.steps[5], deck: deck, record: student)
        precondition(check.suffix(2).map(\.id) == Array(first.suffix(2)))
        for _ in 0..<50 {
            var round = PerchLesson.challenge(deck)!
            precondition(round.length == 9 && Set(round.challenges.map { FieldGuide.taxon($0.bird.id) }).count == 9)
            for i in 0..<9 {
                let q = round.next(visual: .init(), hearing: .init())!
                precondition(!round.nextIsAudio && q.photos.count == 1 && q.challenge == ChallengeStage.allCases[i/3])
                precondition(q.options.contains { $0.id == q.bird.id } && Set(q.options.map { FieldGuide.taxon($0.id) }).count == 4)
                if q.challenge == .silhouette {
                    let shape = q.photos[0].silhouette!
                    precondition(shape.count >= 6 && shape.count.isMultiple(of: 2) && q.photos[0].outlineHint != nil)
                } else { precondition(q.photos[0].primaryMark != nil) }
                round.results.append(.init(bird: q.bird, heard: false, choice: q.bird.id, improved: false, unsure: false))
            }
            precondition(round.complete && round.next(visual: .init(), hearing: .init()) == nil)
        }
        do {
            let bird = deck.birds.first { $0.photos.contains { $0.silhouette != nil && $0.detailOnly != true } }!
            var learner = PerchProgress()
            var time = Date()
            precondition(learner.difficulty(bird.id) == .beginner)
            for expected in [PerchCatalog.Difficulty.intermediate, .intermediate, .advanced, .expert] {
                learner.record(bird.id, choice: bird.id, file: "old", unsure: false, now: time)
                time = learner.reviews![bird.id]!.due
                precondition(learner.difficulty(bird.id) == expected)
            }
            let expert = deck.question(learner, previous: nil, target: bird)!
            precondition(expert.adaptiveStage != nil && expert.challenge == nil && expert.photos.count == 1)
            precondition(deck.question(learner, previous: nil, target: bird, hearing: true)!.prompt == nil)
            learner.record(bird.id, choice: "wrong", file: expert.photos[0].file, unsure: false, now: time)
            precondition(learner.difficulty(bird.id) == .beginner)
        }
        try testAtlas(deck, url: URL(fileURLWithPath: CommandLine.arguments[2]))
        let old = #"{"easy":false,"groups":[],"imageCount":3,"scores":{"song-sparrow":{"correct":1,"total":2}}}"#
        var p = try JSONDecoder().decode(PerchProgress.self, from: Data(old.utf8))
        let song = "song-sparrow", house = "house-sparrow"
        let photo = deck.birds.first { $0.id == song }!.photos[0].file
        do {
            let calendar = Calendar(identifier: .gregorian)
            let thursday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12))!
            var sight = PerchProgress(), ear = PerchProgress()
            func report(_ date: Date) -> BirdMissions {
                BirdMissions(deck.birds, sight: sight, ear: ear, now: date)
            }
            for delta in -3 ... -1 {
                sight.record(song, choice: song, file: photo, unsure: false, now: calendar.date(byAdding: .day, value: delta, to: thursday)!)
            }
            let old = report(thursday)
            precondition(old.days == 3 && old.quests[1].count == 0)
            ear.record(song, choice: song, file: photo, unsure: false, now: thursday)
            let first = report(thursday)
            precondition(first.streak == 4 && first.rewards(since: old).contains("4-day streak"))
            precondition(report(calendar.date(byAdding: .day, value: 1, to: thursday)!).streak == 4)
            precondition(report(calendar.date(byAdding: .day, value: 2, to: thursday)!).streak == 0)
            precondition(first.days == 4 && first.badges[2].tier == 1 && first.rewards(since: old).contains("Weekly goal reached"))
            sight.record(song, choice: song, file: photo, unsure: false, now: thursday)
            ear.record(song, choice: "wrong", file: photo, unsure: false, now: thursday)
            ear = try JSONDecoder().decode(PerchProgress.self, from: JSONEncoder().encode(ear))
            let repeated = report(thursday)
            precondition(repeated.quests[1].count == 1 && repeated.quests[2].complete && repeated.badges[3].count == 4)
            precondition(repeated.rewards(since: repeated).isEmpty)
            let monday = report(calendar.date(byAdding: .day, value: 4, to: thursday)!)
            precondition(monday.days == 0 && monday.quests[1].count == 0 && monday.badges[0].tier == 1)
            sight.trackFieldFacts(id: song, hit: false, run: 0, length: nil, correct: 0, area: "", choices: [], now: thursday)
            sight.trackFieldFacts(id: song, hit: true, run: 15, length: 20, correct: 20, area: "Asia", choices: [], now: thursday)
            let pins = report(thursday).badges
            precondition(pins.count == 14 && pins.first { $0.id == "fire" }?.tier == 4)
            precondition(pins.first { $0.id == "perfect" }?.complete == true)
            precondition(pins.first { $0.id == "recall" }?.count == 0)
            sight.trackFieldFacts(id: song, hit: true, run: 1, length: nil, correct: 1, area: "Asia", choices: [], now: thursday.addingTimeInterval(86400))
            precondition(report(thursday).badges.first { $0.id == "recall" }?.count == 1)
            precondition(report(thursday).badges.first { $0.id == "globe" }?.count == 1)
            let theme = report(thursday).expedition.group
            for i in 0..<10 {
                sight.badgeFacts?["master:bird\(i)"] = 1
                if i < 5 {
                    sight.trackFieldFacts(id: "bird\(i)", hit: true, run: 1, length: nil, correct: 1, area: "Europe", choices: [], now: thursday, group: theme)
                    ear.trackFieldFacts(id: "bird\(i)", hit: true, run: 1, length: nil, correct: 1, area: "Europe", choices: [], now: thursday, group: theme)
                }
            }
            precondition(report(thursday).title == "Birdwatcher" && report(thursday).expeditionCount == 5)
            precondition(sight.badgeFacts?["visit:2026-12-21:Europe"] == 1)
            let january = report(thursday.addingTimeInterval(12*86400))
            precondition(january.expeditionCount == 0 && january.awards.contains("2026-12"))
            sight.clearHistory()
            ear.clearHistory()
            precondition(report(thursday).badges.allSatisfy { $0.count == 0 } && report(thursday).quests[1].count == 0)
        }
        let now = Date(timeIntervalSince1970: 1800000000)
        precondition(p.unlocked(song) && p.daily == nil && p.goal == 10)
        // Same intervals and answer sequence as frontend/scripts/perch.test.mjs.
        var adaptive = PerchProgress()
        for (elapsed, seconds) in [(0,281681),(5,281681),(86400,281681),(604800,1565422),
                                   (604801,293983),(605401,316922),(607201,316922)] {
            adaptive.record(song, choice: elapsed == 604801 ? house : song, file: photo,
                            unsure: false, now: now.addingTimeInterval(Double(elapsed)))
            let check = adaptive.reviews![song]!
            precondition(check.seconds?.rounded() == Double(seconds))
            if elapsed == 5 { precondition(check.anchor == now) }
            if elapsed == 604801 {
                precondition(!adaptive.isDue(song, now: check.anchor!, count: adaptive.count + 2))
                precondition(!adaptive.isDue(song, now: check.anchor!, count: adaptive.count + 300))
            }
            adaptive = try JSONDecoder().decode(PerchProgress.self, from: JSONEncoder().encode(adaptive))
        }
        var history = PerchProgress()
        history.goal = 15
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: now)! }
        precondition(history.mastery(song) == .unseen)
        var grades = PerchProgress()
        for rank in [PerchProgress.Mastery.learning, .familiar, .proficient, .mastered] {
            let reviewTime = grades.reviews?[song]?.due ?? now
            grades.record(song, choice: song, file: photo, unsure: false, now: reviewTime)
            precondition(grades.mastery(song) == rank)
        }
        for offset in [0,1,4,11] {
            history.record(song, choice: song, file: photo, unsure: false, now: day(offset))
        }
        precondition(history.discoveries?[song] == now && history.dayStreak(day(2)) == 2)
        precondition(history.dayStreak(day(3)) == 0 && history.week(ending: day(7)).total == 2)
        history.record(song, choice: house, file: photo, unsure: false, now: day(11))
        let restored = try JSONDecoder().decode(PerchProgress.self, from: JSONEncoder().encode(history))
        precondition(restored.unlocked(song) && restored.activity(day(11)).percentage == "50%")
        history.clearHistory()
        precondition(history.goal == 15 && history.daily == nil && history.discoveries == nil && !history.unlocked(song))
        p.record(song, choice: house, file: photo, unsure: false, now: now)
        precondition(p.count == 3 && p.confusions?[song]?[house] == 1)
        let deadline = now.addingTimeInterval(6*3600)
        precondition(!p.isDue(song, now: now) && p.isDue(song, now: deadline))
        for _ in 1...3 {
            let q = deck.question(p, previous: nil, now: now)!
            precondition(q.bird.id != song)
            p.record(q.bird.id, choice: q.bird.id, file: q.photos[0].file, unsure: false, now: now)
            precondition(!p.isDue(song, now: now))
        }
        let review = deck.question(p, previous: nil, now: deadline, reviewOnly: true)!
        precondition(review.bird.id == song && review.photos[0].file != photo && review.options.contains { $0.id == house })
        p.record(song, choice: song, file: photo, unsure: false, now: deadline)
        precondition(p.reviews?[song]?.after == nil)
        let data = try JSONEncoder().encode(p)
        p = try JSONDecoder().decode(PerchProgress.self, from: data)
        precondition(p.scores[song]?.total == 4 && p.scores[song]?.correct == 2 && p.confusions?[song]?[house] == 1)
        var time = p.reviews![song]!.due
        for _ in 1...6 {
            p.record(song, choice: song, file: photo, unsure: false, now: time)
            let due = p.reviews![song]!.due
            precondition(due > time)
            p.record(song, choice: song, file: photo, unsure: false, now: time)
            precondition(p.reviews?[song]?.due == due)
            time = due
        }
        var misses = PerchProgress()
        var next = now
        for hours in [6,24,48,48] {
            misses.record(song, choice: house, file: photo, unsure: false, now: next)
            precondition(misses.reviews![song]!.due.timeIntervalSince(next) == Double(hours*3600))
            next = misses.reviews![song]!.due
        }
        for target in [85,90,95] {
            let first = PerchProgress.schedule(nil, grade: 4, now: now, count: 1, file: photo, retention: target)
            precondition(abs(first.recall(at: first.due)! - Double(target)/100) < 0.00001)
        }
        for regional in [true,false] {
            let deck = PerchCatalog(birds: Array(deck.birds.prefix(100)), groups: deck.groups)
            var rotation = PerchProgress()
            for b in deck.birds.prefix(50) {
                rotation.record(b.id, choice: "wrong", file: photo, unsure: false, now: day(-3))
            }
            var seen = Set<String>()
            var fresh = 0
            for _ in 0..<60 {
                let id = deck.question(rotation, previous: nil, now: now, regional: regional)!.bird.id
                precondition(seen.insert(id).inserted)
                if rotation.scores[id] == nil { fresh += 1 }
                rotation.record(id, choice: "wrong", file: photo, unsure: false, now: now)
            }
            precondition(fresh >= 30)
        }
        p.record(song, choice: song, file: photo, unsure: true, now: time)
        precondition(p.reviews?[song]?.level == 1)
        precondition(deck.question(p, previous: nil, mode: .mistakes)?.bird.id == song)
        p.clearHistory()
        precondition(p.count == 0 && p.confusions == nil && p.reviews == nil)
        precondition(deck.birds.count >= 1100 && Set(deck.birds.map(\.fieldCue)).count == deck.birds.count)
        var comparisons = 0
        for bird in deck.birds {
            precondition(bird.description?.isEmpty == false && bird.identificationTips?.isEmpty == false)
            precondition(!bird.fieldCue.isEmpty)
            for other in deck.birds where FieldGuide.taxon(bird.id) != FieldGuide.taxon(other.id) {
                let lesson = FieldGuide.lesson(bird, choice: other)
                precondition(!lesson.context.isEmpty && !lesson.next.isEmpty)
                comparisons += 1
            }
        }
        precondition(comparisons == deck.birds.count * (deck.birds.count - 1) - 6)
        print("Verified all \(comparisons) eligible ordered comparisons")
        do {
            var personal = PerchProgress()
            let a = deck.birds[0], b = deck.birds[1], c = deck.birds[2], d = deck.birds[3]
            personal.confusions = [a.id: [b.id: 1, "missing": 4], b.id: [a.id: 1], c.id: [d.id: 3],
                                   "common-redpoll": ["hoary-redpoll": 7]]
            precondition(deck.personalPairs(personal).map(\.misses) == [3, 2])
            let drill = deck.question(personal, previous: c.id, mode: .personal)!
            precondition(Set(drill.options.map(\.id)) == Set([a.id,b.id]))
            let atlas = try JSONDecoder().decode(PerchAtlas.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
            let adaptive = deck.question(personal, previous: nil, target: a, atlas: atlas)!
            precondition(adaptive.options.contains { $0.id == b.id })
            personal.scores[a.id] = .init(correct: 1, total: 5)
            precondition(PerchCatalog.weaknesses([a], personal).first?.name == a.group)
        }
        for bird in deck.birds {
            var history = PerchProgress()
            var used = Set<String>()
            for _ in bird.photos.filter({ $0.detailOnly != true }) {
                let choices = PerchCatalog.photoPool(bird.photos, review: history.reviews?[bird.id], avoid: nil, vary: true)
                let file = choices.first!.file
                precondition(used.insert(file).inserted)
                history.record(bird.id, choice: bird.id, file: file, unsure: false)
            }
        }
        let featured = deck.candidates(p, mode: .lookalikes)
        precondition(featured.count == 2 * FieldGuide.pairs.count)
        for b in featured {
            let other = featured.first { $0.id == FieldGuide.pair(for: b.id)?.other(b.id) }!
            for image in b.photos {
                let features = FieldGuide.features(for: b)
                precondition(features.count == 2)
                for f in features {
                    let focused = FieldGuide.compare(b, photo: image, with: other, feature: f)!
                    precondition(focused.actualMark.feature == f && focused.alternativeMark.feature == f)
                    precondition(FieldGuide.focusPrompt(b, other: other, comparison: focused, misses: 2) != nil)
                }
                let c = FieldGuide.compare(b, photo: image, with: other)!
                let repeatMiss = FieldGuide.compare(b, photo: image, with: other, misses: 2)!
                precondition(repeatMiss.actualMark.feature != c.actualMark.feature)
                precondition(repeatMiss.actual.guideMarks?.contains { $0.feature == repeatMiss.actualMark.feature } == true)
                precondition(c.actualMark.feature == c.alternativeMark.feature)
                precondition(c.actual.file == image.file || image.primaryMark == nil)
                precondition(other.photos.contains { $0.file == c.alternative.file })
            }
        }
        for group in deck.groups {
            p.groups = [group.id]
            for n in 1...5 {
                p.imageCount = n
                for easy in [true,false] {
                    p.easy = easy
                    let q = deck.question(p, previous: nil)!
                    precondition(q.photos.first?.detailOnly != true)
                    precondition(q.bird.groupId == group.id && q.photos.count == min(n, q.bird.photos.count) && Set(q.options.map(\.id)).count == 4)
                    precondition(Set(q.options.map { FieldGuide.taxon($0.id) }).count == 4)
                    let retry = deck.question(p, previous: nil, retry: q, avoid: q.photos[0].file)!
                    precondition(retry.bird.id == q.bird.id && retry.photos[0].file != q.photos[0].file)
                    let pair = deck.question(p, previous: nil, mode: .lookalikes)!
                    precondition(pair.options.count == 2 && pair.options.contains { $0.id == FieldGuide.pair(for: pair.bird.id)?.other(pair.bird.id) })
                }
            }
        }
        print("Passed migration, scheduling, confusion history, all \(featured.flatMap(\.photos).count) comparison photos and 500 practice configurations")
    }
}
