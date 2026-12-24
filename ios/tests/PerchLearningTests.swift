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
        precondition(queued.review && queued.bird.id == due.id && preview.count == 3)
        precondition(preview.scores[first.id] == nil)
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
                if i == 0 {
                    first = id
                    confused = q.options.first { $0.id != id }!.id
                    precondition(q.options.count == 3)
                }
                if i == 6 {
                    precondition(id == first && q.review && q.options.contains { $0.id == confused })
                }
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
        let now = Date(timeIntervalSince1970: 1800000000)
        precondition(p.unlocked(song) && p.daily == nil && p.goal == 10)
        // Same intervals and answer sequence as frontend/scripts/perch.test.mjs.
        var adaptive = PerchProgress()
        for (elapsed, seconds) in [(0,86400),(5,86400),(86400,259200),(604800,703767),
                                   (604801,600),(605401,1800),(607201,75130)] {
            adaptive.record(song, choice: elapsed == 604801 ? house : song, file: photo,
                            unsure: false, now: now.addingTimeInterval(Double(elapsed)))
            let check = adaptive.reviews![song]!
            precondition(check.seconds == Double(seconds))
            if elapsed == 5 { precondition(check.anchor == now) }
            if elapsed == 604801 {
                precondition(!adaptive.isDue(song, now: check.anchor!, count: adaptive.count + 2))
                precondition(adaptive.isDue(song, now: check.anchor!, count: adaptive.count + 3))
            }
            adaptive = try JSONDecoder().decode(PerchProgress.self, from: JSONEncoder().encode(adaptive))
        }
        var history = PerchProgress()
        history.goal = 15
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: now)! }
        precondition(history.mastery(song) == .unseen)
        for (i, rank) in [PerchProgress.Mastery.learning, .familiar, .proficient, .mastered].enumerated() {
            history.record(song, choice: song, file: photo, unsure: false, now: day([0,1,4,11][i]))
            precondition(history.mastery(song) == rank)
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
        precondition(!p.isDue(song, now: now) && p.isDue(song, now: now.addingTimeInterval(600)))
        for i in 1...3 {
            let q = deck.question(p, previous: nil, now: now)!
            precondition(q.bird.id != song)
            p.record(q.bird.id, choice: q.bird.id, file: q.photos[0].file, unsure: false, now: now)
            precondition(p.isDue(song, now: now) == (i == 3))
        }
        let review = deck.question(p, previous: nil, now: now)!
        precondition(review.bird.id == song && review.photos[0].file != photo && review.options.contains { $0.id == house })
        p.record(song, choice: song, file: photo, unsure: false, now: now)
        precondition(p.reviews?[song]?.after == p.count + 6)
        let data = try JSONEncoder().encode(p)
        p = try JSONDecoder().decode(PerchProgress.self, from: data)
        precondition(p.scores[song]?.total == 4 && p.scores[song]?.correct == 2 && p.confusions?[song]?[house] == 1)
        var time = now.addingTimeInterval(1800)
        for days in [1,3,7,14,30,48] {
            p.record(song, choice: song, file: photo, unsure: false, now: time)
            let due = time.addingTimeInterval(Double(days * 86400))
            precondition(p.reviews?[song]?.due == due)
            p.record(song, choice: song, file: photo, unsure: false, now: time)
            precondition(p.reviews?[song]?.due == due)
            time = due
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
                }
                let c = FieldGuide.compare(b, photo: image, with: other)!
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
