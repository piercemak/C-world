import Foundation

nonisolated struct PerchCatalog: Decodable {
    struct Bird: Decodable, Identifiable {
        struct Photo: Decodable {
            let file, photographer: String
            let guideMarks: [FieldGuide.Mark]?
            // Outline vertices in the reference photo's aspect ratio.
            let silhouette: [Int]?
            let outlineHint: String?
            var primaryMark: FieldGuide.Mark? { guideMarks?.first }
            let variantLabel: String?
            let detailOnly: Bool?
            let source: URL?
            let license: String?
            var challenge: Bool {
                guard let label = variantLabel?.lowercased() else { return false }
                return ["female", "juvenile", "immature", "nonbreeding", "eclipse"].contains { label.contains($0) }
            }
        }
        let id, name, group, groupId: String
        let description, identificationTips: String?
        let fieldCue: String
        // Static traits are decoded once. Ranking still uses the learner's current mistakes.
        let traitMask: UInt64
        private enum Keys: String, CodingKey {
            case id, name, group, groupId, description, identificationTips, fieldCue, photos
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            group = try c.decode(String.self, forKey: .group)
            groupId = try c.decode(String.self, forKey: .groupId)
            description = try c.decodeIfPresent(String.self, forKey: .description)
            identificationTips = try c.decodeIfPresent(String.self, forKey: .identificationTips)
            fieldCue = try c.decode(String.self, forKey: .fieldCue)
            photos = try c.decode([Photo].self, forKey: .photos)
            traitMask = (fieldCue + " " + (identificationTips ?? "")).lowercased()
                .split { !$0.isLetter }.reduce(UInt64(0)) { $0 | (PerchCatalog.marks[$1] ?? 0) }
        }
        var cueHeading: String { fieldCue.prefix(1).uppercased() + fieldCue.dropFirst() }
        let photos: [Photo]
    }
    struct Family: Decodable, Identifiable {
        let id, name: String
        let speciesCount: Int
    }
    let birds: [Bird]
    let groups: [Family]

    static func load<T: Decodable>(_ name: String) throws -> T {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(contentsOf: url))
    }

    struct Question {
        let id = UUID()
        let bird: Bird
        let options: [Bird]
        let photos: [Bird.Photo]
        let review: Bool
        var challenge: ChallengeStage?
        var adaptiveStage: ChallengeStage?
        var difficulty: Difficulty?
        var prompt: ChallengeStage? { challenge ?? adaptiveStage }
    }

    enum Difficulty: String {
        case beginner = "Beginner", intermediate = "Intermediate", advanced = "Advanced", expert = "Expert"
    }

    enum Mode { case practice, lookalikes, personal, mistakes }

    func candidates(_ progress: PerchProgress, mode: Mode) -> [Bird] {
        birds.filter { bird in
            switch mode {
            case .practice: return progress.groups.isEmpty || progress.groups.contains(bird.groupId)
            case .personal: return false // Personal drills select a complete pair below.
            case .lookalikes: return FieldGuide.pair(for: bird.id) != nil
            case .mistakes: return progress.confusions?[bird.id]?.isEmpty == false
            }
        }
    }

    // Calculate on the full filtered list, before spacing and seasonal boosts.
    // Count each encountered species once, only within the reachable prefix.
    static func regionalFocus(_ pool: [Bird], progress: PerchProgress) -> [Bird] {
        var end = min(pool.count, max(12, (pool.count + 3) / 4))
        var i = 0
        while i < end && end < pool.count {
            if (progress.scores[pool[i].id]?.total ?? 0) > 0 { end = min(pool.count, end + 2) }
            i += 1
        }
        return Array(pool.prefix(end))
    }

    // Keep scheduled reviews outside the discovery range available as targets.
    static func withDue(_ pool: [Bird], focus: [Bird], progress: PerchProgress, now: Date) -> [Bird] {
        focus + pool.dropFirst(focus.count).filter { progress.isDue($0.id, now: now) }
    }

    static func regionalPick(_ pool: [Bird], progress: PerchProgress, now: Date,
                             clock: Int, random: () -> Double = { Double.random(in: 0..<1) }) -> Bird? {
        guard !pool.isEmpty else { return nil }
        var buckets = Array(repeating: [Bird](), count: 5)
        var learned = 0
        for bird in pool {
            guard let score = progress.scores[bird.id] else {
                buckets[0].append(bird)
                continue
            }
            if progress.mastery(bird.id) == .mastered {
                buckets[4].append(bird)
                learned += 1
            } else {
                if score.total > score.correct { buckets[1].append(bird) }
                if progress.confusions?[bird.id]?.values.contains(where: { $0 >= 2 }) == true {
                    buckets[3].append(bird)
                }
            }
            if progress.isDue(bird.id, now: now, count: clock) { buckets[2].append(bird) }
        }
        let unseen = buckets[0].count
        if unseen == 0 { buckets[0] = pool.filter { progress.mastery($0.id) != .mastered } }
        let weights = [35,25,20,15,5].enumerated().map { buckets[$0.offset].isEmpty ? 0 : $0.element }
        var roll = random() * Double(weights.reduce(0,+))
        for (index, weight) in weights.enumerated() {
            roll -= Double(weight)
            if roll >= 0 { continue }
            let choices = buckets[index]
            let remaining = Double(max(0, unseen - learned)) / Double(pool.count)
            let exponent = index == 0 ? 1 + 2 * remaining : 1
            return choices[Int(pow(random(), exponent) * Double(choices.count))]
        }
        return pool.randomElement()
    }

    // Apply spacing before any regional or confusion weighting.
    static func rotation(_ candidates: [Bird], _ progress: PerchProgress, now: Date, count: Int, reviewOnly: Bool = false, lesson: Bool = false) -> [Bird] {
        // After repeated misses, make space for other birds without changing
        // the stored due date. Explicit review remains available immediately.
        let rested = lesson && !reviewOnly ? candidates.filter { bird in
            guard let review = progress.reviews?[bird.id], (review.misses ?? 0) >= 2,
                  let anchor = review.anchor else { return true }
            return count - review.last >= 30 || now.timeIntervalSince(anchor) >= 6 * 86400
        } : candidates
        let pool = rested.isEmpty ? candidates : rested
        let due = pool.filter { progress.isDue($0.id, now: now) }
        // Only let a past mix-up break close ties. Older work must get a turn.
        func oldestDue() -> [Bird] {
            let cutoff = (due.compactMap { progress.reviews?[$0.id]?.due }.min() ?? now).addingTimeInterval(12 * 3600)
            return due.filter { (progress.reviews?[$0.id]?.due ?? now) <= cutoff }
        }
        if reviewOnly { return oldestDue() }
        let unseen = pool.filter { progress.scores[$0.id] == nil }
        // Daily lessons have limited slots. Free practice retains its discovery cadence.
        let interval = !lesson || due.count < 5 ? 2 : due.count < 16 ? 4 : 8
        if !unseen.isEmpty && (due.isEmpty || count % interval == interval - 1) { return unseen }
        if !due.isEmpty { return oldestDue() }
        func last(_ bird: Bird) -> Int { progress.reviews?[bird.id]?.last ?? -1 }
        let oldest = pool.map(last).min()
        return pool.filter { last($0) == oldest }
    }

    struct Mixup {
        let first, second: Bird
        var misses: Int
    }

    // The catalog currently has up to five views. Prefer unused full views,
    // then the least recent one. Keep detail crops out of identification prompts.
    static func photoPool(_ photos: [Bird.Photo], review: PerchProgress.Review?,
                          avoid: String?, vary: Bool) -> [Bird.Photo] {
        let full = photos.filter { $0.detailOnly != true }
        let recent = [avoid, review?.file].compactMap { $0 } + (review?.priorPhotos ?? [])
        func age(_ photo: Bird.Photo) -> Int { recent.firstIndex(of: photo.file) ?? Int.max }
        let oldest = full.map(age).max()
        let fresh = full.filter { age($0) == oldest }
        let prior = full.first { $0.file == recent.first }?.variantLabel?.lowercased()
        let varied = fresh.filter { $0.variantLabel != nil && $0.variantLabel?.lowercased() != prior }
        return vary && !varied.isEmpty ? varied : fresh
    }

    func personalPairs(_ progress: PerchProgress) -> [Mixup] {
        guard let mistakes = progress.confusions, !mistakes.isEmpty else { return [] }
        let index = Dictionary(uniqueKeysWithValues: birds.map { ($0.id, $0) })
        var result = [String: Mixup]()
        for (id, guesses) in mistakes {
            for (other, count) in guesses where count > 0 {
                guard let a = index[min(id, other)], let b = index[max(id, other)],
                      FieldGuide.taxon(id) != FieldGuide.taxon(other) else { continue }
                let key = a.id + " " + b.id
                result[key, default: Mixup(first: a, second: b, misses: 0)].misses += count
            }
        }
        return result.values.filter { $0.misses >= 2 }.sorted { $0.misses > $1.misses }
    }

    private func drill(_ progress: PerchProgress, previous: String?, retry: Question?, avoid: String?) -> Question? {
        let pairs = personalPairs(progress)
        let fresh = pairs.filter { $0.first.id != previous && $0.second.id != previous }
        let pool = fresh.isEmpty ? pairs : fresh
        guard !pool.isEmpty else { return nil }
        // Favor frequent mix-ups while keeping every eligible pair reachable.
        let roll = Double.random(in: 0..<1)
        let pair = pool[Int(roll * roll * Double(pool.count))]
        let options = retry?.options ?? [pair.first, pair.second].shuffled()
        guard let bird = retry?.bird ?? options.randomElement() else { return nil }
        let last = avoid ?? progress.reviews?[bird.id]?.file
        var photos = bird.photos.shuffled().sorted {
            func priority(_ photo: Bird.Photo) -> Int { photo.detailOnly == true ? 2 : photo.file == last ? 1 : 0 }
            return priority($0) < priority($1)
        }
        if let first = Self.photoPool(photos, review: progress.reviews?[bird.id], avoid: avoid, vary: true).first,
           let i = photos.firstIndex(where: { $0.file == first.file }) { photos.swapAt(0,i) }
        return Question(bird: bird, options: options, photos: Array(photos.prefix(max(1, progress.imageCount))), review: false)
    }

    static func weaknesses(_ birds: [Bird], _ progress: PerchProgress) -> [(name: String, score: PerchProgress.Score)] {
        var groups = [String: PerchProgress.Score]()
        for bird in birds {
            guard let score = progress.scores[bird.id] else { continue }
            groups[bird.group, default: .init()].total += score.total
            groups[bird.group, default: .init()].correct += score.correct
        }
        return groups.filter { $0.value.total >= 5 && $0.value.accuracy < 0.8 }
            .map { (name: $0.key, score: $0.value) }
            .sorted { $0.score.accuracy == $1.score.accuracy ? $0.name < $1.name : $0.score.accuracy < $1.score.accuracy }
    }

    private static let marks: [Substring: UInt64] = Dictionary(uniqueKeysWithValues: "white black gray grey yellow brown blue red green pink orange purple buff pale dark rusty streaked spotted striped barred mask bib crest crown patch spots stripes streaks bars ring eyebrow long short curved pointed forked thick thin hooked rounded".split(separator: " ").enumerated().map { ($0.element, UInt64(1) << $0.offset) })

    func question(_ progress: PerchProgress, previous: String?, mode: Mode = .practice,
                  now: Date = Date(), retry: Question? = nil, avoid: String? = nil, target: Bird? = nil,
                  anticipatingAnswer: Bool = false, regional: Bool = false, hearing: Bool = false, reviewOnly: Bool = false, atlas: PerchAtlas? = nil) -> Question? {
        if mode == .personal { return drill(progress, previous: previous, retry: retry, avoid: avoid) }
        let candidates = candidates(progress, mode: mode)
        let scoped = regional && mode == .practice && !reviewOnly
        let optionsPool = scoped ? Self.regionalFocus(candidates, progress: progress) : birds
        let pool = scoped ? Self.withDue(candidates, focus: optionsPool, progress: progress, now: now) : candidates
        let eligible = pool.count > 1 ? pool.filter { $0.id != previous } : pool
        // With multiple choices of target, the current bird is excluded.
        // Its answer advances the review clock without altering any other score.
        if anticipatingAnswer && (previous == nil || pool.count < 2) { return nil }
        let clock = progress.count + (anticipatingAnswer ? 1 : 0)
        let choices = Self.rotation(eligible, progress, now: now, count: clock, reviewOnly: reviewOnly)
        let adaptive = regional && target == nil && retry == nil
            ? (atlas?.regionalTarget(choices, filter: progress.localFilter ?? .init(), history: progress, count: clock, now: now) ?? Self.regionalPick(choices, progress: progress, now: now, clock: clock)) : nil
        let selected = target ?? retry?.bird ?? adaptive ?? choices.randomElement()
        guard let bird = selected, !bird.photos.isEmpty else { return nil }
        var others = optionsPool.filter { FieldGuide.taxon($0.id) != FieldGuide.taxon(bird.id) }.shuffled()
        let pair = FieldGuide.pair(for: bird.id)?.other(bird.id)
        let mistakes = progress.confusions?[bird.id] ?? [:]
        let level = progress.difficulty(bird.id)
        let beginner = !hearing && level == .beginner && mode == .practice && retry == nil
        if mode == .lookalikes {
            others = others.filter { $0.id == pair }
        } else if !progress.easy || mode == .mistakes || retry != nil {
            let traits = hearing ? UInt64(0) : bird.traitMask
            let habitats = Set(atlas?.habitats[bird.id] ?? [])
            var nearby = Set<String>()
            for seasons in (atlas?.continentalLists ?? [:]).values {
                for ids in seasons.values where ids.contains(bird.id) { nearby.formUnion(ids) }
            }
            // Score once per candidate. Stable sorting keeps equally good alternatives varied.
            let ranked = others.map { other -> (Bird, Int) in
                let misses = mistakes[other.id] ?? 0
                var score = misses > 0 ? 100 + min(10, misses) * 30 : 0
                if bird.groupId == other.groupId { score += hearing ? 3 : 9 }
                if hearing, let a = atlas?.recordings[bird.id]?.focus, let b = atlas?.recordings[other.id]?.focus {
                    let match = a.similarity(b)
                    score += level == .beginner ? (20 - match) / 2 : match
                }
                if !hearing && pair == other.id { score += 25 }
                if traits != 0 { score += min(8, (traits & other.traitMask).nonzeroBitCount * 2) }
                if !habitats.isDisjoint(with: atlas?.habitats[other.id] ?? []) { score += 3 }
                if nearby.contains(other.id) { score += 4 }
                return (other, score)
            }.sorted { $0.1 > $1.1 }.map { $0.0 }
            // Keep the strongest comparison, rotate the rest of the shortlist.
            // Prefer four distinct groups or four peers over one telltale pair.
            if let first = ranked.first {
                let rest = ranked.dropFirst().prefix(10).shuffled()
                let peers = ranked.filter { $0.groupId == bird.groupId }
                let lock = (mistakes[first.id] ?? 0) > 0 || (!hearing && pair == first.id)
                if !beginner && peers.count >= 3 && first.groupId == bird.groupId {
                    others = [first] + peers.dropFirst().prefix(8).shuffled() + ranked
                } else {
                    var groups: Set<String> = [bird.groupId]
                    var varied: [Bird] = []
                    if lock {
                        varied.append(first)
                        groups.insert(first.groupId)
                    }
                    for other in [first] + rest + ranked {
                        if varied.count == 3 { break }
                        if groups.insert(other.groupId).inserted { varied.append(other) }
                    }
                    others = varied + [first] + rest + ranked
                }
            }
        }
        var seen = Set<String>()
        var options: [Bird] = []
        for candidate in others {
            if seen.insert(FieldGuide.taxon(candidate.id)).inserted { options.append(candidate) }
            if options.count == (mode == .lookalikes ? 1 : 3) { break }
        }
        var photos = bird.photos.shuffled()
        let lastPhoto = avoid ?? progress.reviews?[bird.id]?.file
        if let index = photos.firstIndex(where: { $0.file == lastPhoto }) {
            photos.append(photos.remove(at: index))
        }
        let availablePhotos = Self.photoPool(photos, review: progress.reviews?[bird.id],
                                             avoid: avoid, vary: level != .beginner || mode == .lookalikes)
        var preferred = availablePhotos.first
        var prompt: ChallengeStage?
        if !hearing && mode == .practice && retry == nil {
            if level == .beginner {
                preferred = availablePhotos.first { !$0.challenge } ?? preferred
            } else if level == .advanced || level == .expert {
                preferred = availablePhotos.first { $0.challenge } ?? preferred
                if level == .advanced, preferred?.challenge != true, clock % 3 == 0,
                   let image = availablePhotos.first(where: { $0.primaryMark != nil }) {
                    preferred = image
                    prompt = .partial
                } else if level == .expert {
                    let marked = availablePhotos.filter { $0.primaryMark != nil || ($0.silhouette?.count ?? 0) >= 6 }
                    if let image = marked.randomElement() {
                        preferred = image
                        prompt = (image.silhouette?.count ?? 0) >= 6 ? .silhouette : .detail
                    }
                }
            }
        }
        if let preferred, let i = photos.firstIndex(where: { $0.file == preferred.file }) {
            photos.swapAt(0, i)
        }
        return Question(bird: bird, options: ([bird] + options).shuffled(),
                        photos: Array(photos.prefix(prompt == nil ? max(1, progress.imageCount) : 1)),
                        review: retry != nil || progress.isDue(bird.id, now: now, count: clock),
                        adaptiveStage: prompt, difficulty: mode == .practice && !hearing && retry == nil ? level : nil)
    }
}

nonisolated struct PerchProgress: Codable {
    struct Score: Codable {
        var correct = 0, total = 0
        var accuracy: Double { Double(correct) / Double(max(1, total)) }
        var percentage: String { "\(Int((accuracy * 100).rounded()))%" }
        mutating func add(_ hit: Bool) {
            total += 1
            if hit { correct += 1 }
        }
    }
    struct Review: Codable {
        let level: Int
        let last: Int
        let file: String
        let due: Date
        let after: Int?
        var anchor: Date?
        var seconds: Double?
        var lapses: Int?
        var model: Int?
        var difficulty: Double?
        var misses: Int?
        var grade: Int?
        var priorPhotos: [String]?
        static let factor = pow(0.9, -5.0) - 1

        func recall(at now: Date) -> Double? {
            guard let anchor, let seconds, seconds > 0 else { return nil }
            let elapsed = max(0, now.timeIntervalSince(anchor)) / seconds
            return model == 6 ? pow(1 + Self.factor * elapsed, -0.2) : 1 / (1 + elapsed / 9)
        }
    }
    var retention: Int?
    var easy = false
    var imageCount = 3
    var groups: Set<String> = []
    var scores: [String: Score] = [:]
    // Optional additions allow profiles saved by the original Perch build to decode.
    var reviews: [String: Review]?
    var confusions: [String: [String: Int]]?
    var lastCorrectDay: [String: String]?
    var daily: [String: Score]?
    var badgeFacts: [String: Int]?

    // Older progress endpoints acknowledge answer counters without merging new facts.
    // Keep only unsent deltas pending. An unchanged device must respect a remote reset.
    func unacknowledgedFacts(base: PerchProgress, response: PerchProgress) -> [String: Int] {
        (badgeFacts ?? [:]).filter { key, value in
            guard base.badgeFacts?[key] != value else { return false }
            guard let saved = response.badgeFacts?[key] else { return true }
            return key.hasPrefix("at:") ? saved > value : saved < value
        }
    }

    mutating func trackFieldFacts(id: String, hit: Bool, run: Int, length: Int?, correct: Int,
                                  area: String, choices: [String], now: Date, group: String = "") {
        if badgeFacts == nil { badgeFacts = [:] }
        let best = badgeFacts?["run"] ?? 0
        if run > best { badgeFacts?["run"] = run }
        if let length {
            badgeFacts?["flight"] = 1
            if length == 20 && correct == length { badgeFacts?["perfect"] = 1 }
            let hour = Calendar.current.component(.hour, from: now)
            if hour < 8 { badgeFacts?["early"] = 1 }
            if hour >= 20 { badgeFacts?["owl"] = 1 }
        }
        let stamp = Int(now.timeIntervalSince1970)
        guard hit else { badgeFacts?["miss:"+id] = stamp; return }
        let calendar = Calendar(identifier: .gregorian)
        if !area.isEmpty {
            badgeFacts?["area:"+area] = 1
            let offset = (calendar.component(.weekday, from: now) + 5) % 7
            if let monday = calendar.date(byAdding: .day, value: -offset, to: now) {
                let week = Self.dayKey(monday).split(separator: "-").map { $0.count == 1 ? "0"+String($0) : String($0) }.joined(separator: "-")
                badgeFacts?["visit:"+week+":"+area] = 1
            }
        }
        let month = calendar.component(.month, from: now)
        if BirdMissions.trips[month-1].group == group {
            badgeFacts?["trip:\(calendar.component(.year, from: now))-\(month):"+id] = 1
        }
        if mastery(id) == .mastered { badgeFacts?["master:"+id] = 1 }
        if let last = badgeFacts?["miss:"+id], stamp - last >= 86400 {
            badgeFacts?["recall:"+id] = 1
            for other in choices where (confusions?[id]?[other] ?? 0) > 0 {
                badgeFacts?["pair:" + [id,other].sorted().joined(separator: "|")] = 1
            }
        }
    }
    var favorites: Set<String>?
    func collectionRank(_ id: String) -> String {
        guard unlocked(id) else { return "Undiscovered" }
        switch mastery(id) {
        case .mastered: return "Mastered"
        case .familiar, .proficient: return "Familiar"
        default: return "Discovered"
        }
    }
    var discoveries: [String: Date]?
    var lessonLength: Int?
    var dailyGoal: Int?
    var localFilter: PerchAtlas.Filter?
    var goal: Int {
        get { dailyGoal ?? 10 }
        set { dailyGoal = max(1, min(100, newValue)) }
    }

    enum Mastery: String, CaseIterable {
        case unseen = "Unseen", learning = "Learning", familiar = "Familiar"
        case proficient = "Proficient", mastered = "Mastered"
    }

    func unlocked(_ id: String) -> Bool { (scores[id]?.correct ?? 0) > 0 }

    func difficulty(_ id: String) -> PerchCatalog.Difficulty {
        // Transfer confidence within one modality, never mastery or a review grade.
        if !easy && scores[id] == nil && count >= 30 {
            let hits = scores.values.reduce(0) { $0 + $1.correct }
            if Double(hits) >= 0.85 * Double(count) { return .intermediate }
        }
        guard !easy, let score = scores[id], let review = reviews?[id],
              review.level >= 2, score.accuracy >= 0.5 else { return .beginner }
        if review.level >= 5 && score.accuracy >= 0.8 { return .expert }
        if review.level >= 4 && score.accuracy >= 0.65 { return .advanced }
        return .intermediate
    }

    func mastery(_ id: String) -> Mastery {
        guard let score = scores[id], score.total > 0 else { return .unseen }
        let level = reviews?[id]?.level ?? 0
        if level >= 5 && score.accuracy >= 0.8 { return .mastered }
        if level >= 4 && score.accuracy >= 0.65 { return .proficient }
        if level >= 3 { return .familiar }
        return .learning
    }

    static func dayKey(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
    }

    func activity(_ date: Date) -> Score { daily?[Self.dayKey(date)] ?? Score() }

    func dayStreak(_ now: Date, including other: PerchProgress? = nil) -> Int {
        func studied(_ day: Date) -> Bool {
            activity(day).total > 0 || (other?.activity(day).total ?? 0) > 0
        }
        var day = Calendar.current.startOfDay(for: now)
        var days = 0
        if !studied(day) { day = Calendar.current.date(byAdding: .day, value: -1, to: day)! }
        while studied(day) {
            days += 1
            day = Calendar.current.date(byAdding: .day, value: -1, to: day)!
        }
        return days
    }

    func week(ending date: Date) -> Score {
        (0..<7).reduce(into: Score()) { result, offset in
            let score = activity(Calendar.current.date(byAdding: .day, value: -offset, to: date)!)
            result.total += score.total
            result.correct += score.correct
        }
    }

    var count: Int { scores.values.reduce(0) { $0 + $1.total } }

    func isDue(_ id: String, now: Date, count: Int? = nil) -> Bool {
        guard let review = reviews?[id] else { return false }
        return review.due <= now
    }

    mutating func record(_ id: String, choice: String, file: String, unsure: Bool, now: Date = Date(), effortless: Bool = false, target: Int? = nil) {
        let hit = id == choice
        if daily == nil { daily = [:] }
        daily?[Self.dayKey(now), default: Score()].add(hit)
        if hit {
            if lastCorrectDay == nil { lastCorrectDay = [:] }
            lastCorrectDay?[id] = Self.dayKey(now)
        }
        if hit && !unlocked(id) {
            if discoveries == nil { discoveries = [:] }
            discoveries?[id] = now
        }
        scores[id, default: Score()].add(hit)
        if !hit {
            if confusions == nil { confusions = [:] }
            confusions?[id, default: [:]][choice, default: 0] += 1
        }
        let previous = reviews?[id]
        let grade = !hit ? 1 : unsure ? 2 : effortless ? 4 : 3
        var review = Self.schedule(previous, grade: grade, now: now, count: count, file: file,
                                   retention: target ?? retention ?? 90)
        if file.hasSuffix(".webp"), let previous {
            review.priorPhotos = Array(([previous.file] + (previous.priorPhotos ?? [])).filter { $0 != file }.prefix(4))
        }
        if reviews == nil { reviews = [:] }
        reviews?[id] = review
    }

    // FSRS-6 default parameters. Keep in sync with learning.js.
    static func schedule(_ old: Review?, grade: Int, now: Date, count: Int, file: String, retention: Int) -> Review {
        let day = 86400.0
        let level = old?.level ?? 1
        if grade >= 3, level > 0, let old, old.due > now {
            return Review(level: level, last: count, file: file, due: old.due, after: nil,
                          anchor: old.anchor, seconds: old.seconds, lapses: old.lapses,
                          model: old.model, difficulty: old.difficulty, misses: old.misses, grade: old.grade)
        }
        func initial(_ n: Int) -> Double { 8.0114 - exp(0.57 * Double(n-1)) }
        func clamp(_ x: Double) -> Double { min(10, max(1, x)) }
        var difficulty = clamp(initial(grade))
        var stability = [0.2172, 1.1771, 3.2602, 16.1507][grade-1]
        if let old, let anchor = old.anchor, let seconds = old.seconds, let recall = old.recall(at: now) {
            let s = seconds / day
            let d = old.difficulty ?? clamp(initial(level < 2 ? level+1 : 3))
            let adjusted = d - 2.0966 * Double(grade-3) * (10-d) / 9
            difficulty = clamp(0.0069 * initial(4) + 0.9931 * adjusted)
            if now.timeIntervalSince(anchor) < day {
                let growth = exp(0.7536 * (Double(grade-3) + 0.3332)) * pow(s,-0.1437)
                stability = s * (grade >= 3 ? max(1,growth) : growth)
            } else if grade == 1 {
                let forgotten = 1.849 * pow(d,-0.1133) * (pow(s+1,0.3127)-1) * exp((1-recall)*2.2934)
                stability = min(forgotten, s / exp(0.7536 * 0.3332))
            } else {
                let bonus = grade == 2 ? 0.2191 : grade == 4 ? 3.0004 : 1.0
                stability = s * (1 + exp(1.5261) * (11-d) * pow(s,-0.112) * expm1((1-recall)*1.0178) * bonus)
            }
        }
        let seconds = max(0.001, stability) * day
        let target = [85,90,95].contains(retention) ? Double(retention)/100 : 0.9
        let misses = grade == 1 ? (old?.misses ?? 0)+1 : 0
        let hours = grade == 1 ? [6,24,48][min(2,misses-1)] : (grade == 2 ? 12 : 24)
        let proposed = (seconds * (pow(target,-5.0)-1) / Review.factor).rounded()
        let interval = min(365*day, max(Double(hours)*3600, proposed))
        let next = grade < 3 ? grade-1 : min(6, max(2,level+1))
        return Review(level: next, last: count, file: file, due: now.addingTimeInterval(interval), after: nil,
                      anchor: now, seconds: seconds, lapses: (old?.lapses ?? 0) + (grade == 1 && level >= 2 ? 1 : 0),
                      model: 6, difficulty: difficulty, misses: misses, grade: grade)
    }

    mutating func clearHistory() {
        badgeFacts = nil
        lastCorrectDay = nil
        daily = nil
        discoveries = nil
        scores.removeAll()
        reviews = nil
        confusions = nil
    }
}

// The comparison notes use Cornell Lab's All About Birds ID guides for these
// listed species. Coordinates refer to the original, uncropped NABirds photos.
nonisolated enum FieldGuide {
    // Preserve historical NABirds IDs and saved progress. These pairs are
    // currently treated as one species and should never compete on a card.
    static func taxon(_ id: String) -> String {
        switch id {
        case "northwestern-crow": return "american-crow"
        case "hoary-redpoll": return "common-redpoll"
        case "pacific-slope-flycatcher": return "cordilleran-flycatcher"
        default: return id
        }
    }

    struct Lesson {
        let context: String
        let next: String
    }

    // Some pairs require a range, sound or flight check even with a good photo.
    private static let contrasts: [String: Lesson] = [
        "american-crow fish-crow": Lesson(context: "Both are glossy black crows with overlapping sizes.", next: "Listen for Fish Crow’s nasal call. A still photo often leaves this one unresolved."),
        "american-crow common-raven": Lesson(context: "Both can look entirely black, and size is hard to judge alone.", next: "Check the tail in flight. Raven usually shows a wedge and American Crow a fan."),
        "canada-goose cackling-goose": Lesson(context: "Both have a black neck and white chinstrap.", next: "Compare bill length to the head. Cackling usually has a much shorter bill. Neck posture can fool you."),
        "greater-scaup lesser-scaup": Lesson(context: "The two scaup have very similar body patterns.", next: "Check the head on a relaxed bird from several angles. A rear peak favors Lesser. Diving can flatten that peak."),
        "greater-yellowlegs lesser-yellowlegs": Lesson(context: "Both are long-legged shorebirds with yellow legs.", next: "Use the head as a ruler for the bill in profile. Look for extra length and a slight upturn on Greater."),
        "eastern-meadowlark western-meadowlark": Lesson(context: "Both have yellow underparts and a dark chest V.", next: "Listen for Eastern’s clearer whistles or Western’s bubbling song. The cheek color is only supporting evidence."),
        "pacific-wren winter-wren": Lesson(context: "Both are tiny brown wrens with very short raised tails.", next: "Use breeding location and song. A single view of the plumage is rarely decisive."),
        "juniper-titmouse oak-titmouse": Lesson(context: "These nearly plain gray birds share a small crest.", next: "Check range and habitat. Interior juniper woodland favors Juniper and Pacific oak woodland favors Oak."),
        "loggerhead-shrike northern-shrike": Lesson(context: "Both have a dark mask and a hooked bill.", next: "Trace the mask toward the bill. Northern’s often narrows there. Check the longer hook too."),
        "louisiana-waterthrush northern-waterthrush": Lesson(context: "Both walk along water with streaked underparts and a pale eyebrow.", next: "Check the rear eyebrow and throat together. A widening stripe and cleaner throat favor Louisiana."),
        "bay-breasted-warbler blackpoll-warbler": Lesson(context: "Both can look olive in fall with two pale wing bars.", next: "Check beneath the tail for creamy Bay-breasted or white Blackpoll feathers, then check for Blackpoll’s yellow feet."),
        "eastern-towhee spotted-towhee": Lesson(context: "Both have rusty flanks framing a white belly.", next: "Look above the folded wing for white back spots on Spotted Towhee. Eastern has a plainer back."),
        "chipping-sparrow american-tree-sparrow": Lesson(context: "Both can show a rusty cap above a gray breast.", next: "Check for American Tree Sparrow’s two-tone bill and central breast spot. Chipping often has a stronger dark eye line."),
        "song-sparrow lincolns-sparrow": Lesson(context: "Both have streaky breasts and patterned faces.", next: "Compare streak width. Fine pencil lines through a buff band suggest Lincoln’s. Broader marks favor Song."),
        "golden-crowned-kinglet ruby-crowned-kinglet": Lesson(context: "Both are tiny olive birds with wing bars. The crown can be hidden.", next: "Start at the eye. Look for bold head stripes on Golden-crowned and a broken pale ring on Ruby-crowned."),
        "bohemian-waxwing cedar-waxwing": Lesson(context: "Both have swept crests, dark masks and yellow tail tips.", next: "Check beneath the tail for cinnamon on Bohemian or white on Cedar."),
        "black-tailed-gnatcatcher blue-gray-gnatcatcher": Lesson(context: "Both are tiny gray birds with long mobile tails.", next: "Wait for the underside of the tail. Mostly black favors Black-tailed and mostly white favors Blue-gray."),
        "bank-swallow northern-rough-winged-swallow": Lesson(context: "Both are brown-backed swallows with pale bellies.", next: "Check for a distinct brown collar on Bank or a gradual fade from dusky throat to white belly on Rough-winged."),
        "black-capped-chickadee carolina-chickadee": Lesson(context: "Both have a black cap and bib with a white cheek.", next: "Check the pale feather edges on the wing, usually broader on Black-capped. Listen for the song where ranges meet."),
        "scarlet-tanager summer-tanager": Lesson(context: "Breeding males can both look bright red and females yellowish.", next: "Look at the wings. Scarlet’s contrast strongly with the body, especially on males. Summer’s blend in."),
        "red-crossbill white-winged-crossbill": Lesson(context: "Both have crossing bill tips as adults.", next: "Look for two broad white wing bars on White-winged. Red usually has plain dark wings."),
        "hermit-thrush swainsons-thrush": Lesson(context: "Both have brown backs and spotted pale breasts.", next: "Look for buff spectacles on Swainson’s or a contrasting rusty tail on Hermit."),
        "black-billed-magpie yellow-billed-magpie": Lesson(context: "Both have long tails and white shoulder patches.", next: "Check the bill and the bare skin near the eye. Both are yellow on Yellow-billed Magpie.")
    ]

    private static let shared: [String: String] = [
        "ducks-geese-and-swans": "A swimming profile can hide the legs and body shape. Compare the head and bill first.",
        "grouse-quail-and-allies": "Both have compact bodies built for life on the ground. Check the head pattern and tail.",
        "loons": "Both sit low with long necks. Check bill angle and the border between the cheek and throat.",
        "grebes": "Both dive and sit low in the water. Compare the bill outline and where the cap meets the eye.",
        "frigatebirds-boobies-cormorants-darters-and-allies": "Both catch fish. Compare the bill tip and the outline of the neck.",
        "pelicans-herons-ibises-and-allies": "A long bill near water is only a starting point. Trace its shape from base to tip.",
        "hawks-kites-eagles-and-allies": "Both have hooked bills. Check wing proportions and the tail before judging color.",
        "caracaras-and-falcons": "Both have hooked bills. Compare face markings and the outline of the wings.",
        "cranes-and-rails": "Wetland surroundings can fit both. Compare the bill and neck proportions.",
        "plovers-sandpipers-and-allies": "Shorebird plumage changes with season. Compare the bill against the head and check the legs.",
        "skuas-and-alcids": "Both show black and white in summer. Check the white wing patch for a dark intrusion.",
        "gulls-terns-and-allies": "Both can show long pointed wings. Check the bill and wing tips, allowing for age.",
        "pigeons-and-doves": "Both have small heads on plump bodies. Check the folded wing and tail outline.",
        "cuckoos": "Both have long tails. Compare the bill and the tips of the tail feathers.",
        "owls": "Both have forward-facing eyes. Compare the facial disk and markings below it.",
        "swifts-and-hummingbirds": "Fast wingbeats can obscure shape. Compare the bill and the tail at rest.",
        "woodpeckers": "A trunk-clinging pose fits both. Check the back pattern and bill length relative to the head.",
        "tyrant-flycatchers": "Both can catch insects in flight. Check wing bars, eye markings and tail edges. Voice may be necessary.",
        "vireos": "Both have sturdy bills with a slight hook. Compare the eye pattern and wing bars.",
        "jays-magpies-and-crows": "Both have sturdy bills. Check the head outline and tail proportions.",
        "swallows": "Long wings and fast flight fit both. Watch the rump and throat when the bird banks.",
        "chickadees-and-titmice": "Both have short bills and compact bodies. Compare the crown and cheek pattern.",
        "nuthatches": "Both climb headfirst down trunks. Check the cap, cheek and breast together.",
        "wrens": "Brown plumage and a raised tail fit many wrens. Check eyebrow contrast and tail length.",
        "thrushes": "Similar upright postures can be misleading. Check the eye surround, breast and tail.",
        "mockingbirds-thrashers-and-allies": "Both have long tails. Compare the curve of the bill and the pattern below.",
        "wood-warblers": "Small insect hunters can change dramatically with age and season. Compare face markings and wing bars.",
        "new-world-sparrows-and-allies": "Both have seed bills. Compare the face pattern and how markings are distributed across the breast.",
        "cardinals-grosbeaks-and-allies": "Both have substantial bills. Check bill shape and the folded wing, especially on duller birds.",
        "blackbirds-and-allies": "Both have pointed bills. Compare head markings and tail length, allowing for differences between the sexes.",
        "finches-and-allies": "Both have seed-opening bills. Compare bill depth and the pattern of the folded wing."
    ]

    // Use curated traits instead of inferring a bird's color from a caption
    // that may describe a different species, a female or winter plumage.
    private static let overlaps: [(Set<String>, String)] = [
        (["american-goldfinch","lesser-goldfinch","pine-warbler","yellow-warbler","wilsons-warbler","yellow-throated-vireo","prairie-warbler","blue-winged-warbler","prothonotary-warbler","canada-warbler","hooded-warbler","yellow-breasted-chat","common-yellowthroat","nashville-warbler","magnolia-warbler","northern-parula","yellow-throated-warbler","yellow-headed-blackbird"], "Both can flash yellow. Trace where the yellow ends, then compare bill thickness and the folded wing."),
        (["house-finch","purple-finch","cassins-finch","pine-grosbeak","red-crossbill","white-winged-crossbill","summer-tanager","scarlet-tanager","northern-cardinal","vermilion-flycatcher"], "Both can show red in males. Look at the bill shape and where the red stops on the wing or belly."),
        (["indigo-bunting","blue-grosbeak","lazuli-bunting","eastern-bluebird","western-bluebird","mountain-bluebird","tree-swallow","barn-swallow","blue-jay","stellers-jay","florida-scrub-jay","mexican-jay","western-scrub-jay"], "Blue upperparts alone can mislead. Check the underside, bill proportions and any wing bars."),
        (["american-crow","fish-crow","common-raven","chihuahuan-raven","boat-tailed-grackle","great-tailed-grackle","common-grackle","brewers-blackbird","rusty-blackbird","bronzed-cowbird","european-starling","black-vulture","brown-headed-cowbird","red-winged-blackbird"], "Both can look nearly black at a distance. Check the tail outline, bill thickness and eye color."),
        (["cedar-waxwing","bohemian-waxwing","loggerhead-shrike","northern-shrike","common-yellowthroat","aberts-towhee","northern-cardinal"], "Both can show a dark mask. Follow its edge around the eye and check the bill shape."),
        (["song-sparrow","savannah-sparrow","fox-sparrow","vesper-sparrow","lincolns-sparrow","pine-siskin","house-finch","purple-finch","cassins-finch","red-winged-blackbird","ovenbird","wood-thrush","swainsons-thrush","hermit-thrush","brown-thrasher","northern-waterthrush","louisiana-waterthrush"], "Both can show dark marks on a pale chest. Compare the width of the marks, how far down they go and the bill shape."),
        (["blue-jay","stellers-jay","northern-cardinal","pyrrhuloxia","phainopepla","cedar-waxwing","bohemian-waxwing","tufted-titmouse","oak-titmouse","juniper-titmouse","bridled-titmouse","black-crested-titmouse","belted-kingfisher","pileated-woodpecker"], "Both have a crest that can lie flat. Check the bill shape and the pattern immediately around the eye."),
        (["red-breasted-nuthatch","white-breasted-nuthatch","brown-headed-nuthatch","pygmy-nuthatch","black-and-white-warbler","brown-creeper","downy-woodpecker","hairy-woodpecker"], "Both explore tree bark. A trunk-clinging pose alone is ambiguous. Check the bill, back pattern and tail support."),
        (["snowy-egret","great-egret","cattle-egret","little-blue-heron","white-ibis","wood-stork","american-white-pelican","snow-goose","rosss-goose","trumpeter-swan","mute-swan","tundra-swan"], "Both can appear mostly white. Follow the bill to its tip, then check the legs and feet if visible.")
    ]

    static func lesson(_ bird: PerchCatalog.Bird, choice: PerchCatalog.Bird) -> Lesson {
        if let pair = pair(for: bird.id), pair.other(bird.id) == choice.id {
            return Lesson(context: pair.shared, next: pair.takeaway)
        }
        let a = taxon(bird.id), b = taxon(choice.id)
        if let contrast = contrasts[a + " " + b] ?? contrasts[b + " " + a] { return contrast }
        let context: String
        if let overlap = overlaps.first(where: { $0.0.contains(a) && $0.0.contains(b) }) {
            context = overlap.1
        } else if bird.groupId == choice.groupId, let common = shared[bird.groupId] {
            context = common
        } else {
            context = "Start with the silhouette. Compare the bill, head and tail of \(bird.name) with \(choice.name) before checking color."
        }
        return Lesson(context: context, next: "Look for \(bird.fieldCue) on \(bird.name). For \(choice.name), check for \(choice.fieldCue).")
    }

    struct Pair {
        let first, second, shared, takeaway: String
        func other(_ id: String) -> String { id == first ? second : first }
    }
    static let pairs = [
        Pair(first: "eurasian-blue-tit", second: "great-tit",
             shared: "Both have yellow bellies, white cheeks and blue in the wing.",
             takeaway: "Check the crown and bib. Blue Tit has a blue cap and a narrow eye stripe. Great Tit has a black hood and black down the belly."),
        Pair(first: "common-wood-pigeon", second: "stock-dove",
             shared: "Both are blue-gray pigeons with iridescent neck feathers.",
             takeaway: "Adult Wood-Pigeon has a white neck patch and a pale eye. Stock Dove shows a green neck patch and dark eye. Young Wood-Pigeons can lack white."),
        Pair(first: "eurasian-coot", second: "eurasian-moorhen",
             shared: "Both are dark waterbirds with a shield above the bill.",
             takeaway: "Adult coots have a white shield and bill. Adult moorhens show a red shield and a yellow bill tip. Try another view if reflections obscure the colors."),
        Pair(first: "goldcrest", second: "common-firecrest",
             shared: "Both tiny olive birds have a bright stripe along the crown.",
             takeaway: "Look below the crown. Firecrest shows a white eyebrow above a dark stripe through the eye. Goldcrest has a much plainer face."),
        Pair(first: "carrion-crow", second: "eurasian-jackdaw",
             shared: "Dark feathers can make these birds look alike at a distance.",
             takeaway: "Compare the nape and iris. Adult Jackdaw has a gray nape and pale eye. Carrion Crow has a black nape and dark eye."),
        Pair(first: "eurasian-curlew", second: "eurasian-whimbrel",
             shared: "Both are streaked brown waders with downcurved bills.",
             takeaway: "Whimbrel usually has bolder head stripes and a shorter bill that bends more near the tip. Curlew has a more evenly curved bill. Compare the head as bill lengths overlap."),
        Pair(first: "song-sparrow", second: "house-sparrow",
             shared: "Both are small, brown birds with patterned backs. The back alone can fool you.",
             takeaway: "Check the breast first. Separate dark streaks suggest Song. House usually has a plain breast or a solid throat bib."),
        Pair(first: "purple-finch", second: "house-finch",
             shared: "Both have thick seed bills. Males can look red and females can look brown and streaky in both species.",
             takeaway: "On males, check how far the red spreads. On brown birds, look for Purple Finch’s stronger face pattern."),
        Pair(first: "downy-woodpecker", second: "hairy-woodpecker",
             shared: "Both have a white back and spotted black wings. Males of both species can have red on the head.",
             takeaway: "Compare the bill with the head in profile. Downy has a short bill. Hairy’s approaches the length of its head."),
        Pair(first: "coopers-hawk", second: "sharp-shinned-hawk",
             shared: "Both have long, banded tails and similar plumage. Size overlaps, and posture changes the silhouette.",
             takeaway: "Check several clues together. Cooper’s usually has a larger, flatter head and heavier legs. Sharp-shinned tends to look round-headed and slender-legged."),
        Pair(first: "great-egret", second: "snowy-egret",
             shared: "Both are white waders with long necks. Their dark legs alone can mislead you.",
             takeaway: "Great usually has a yellow bill and dark feet. Adult Snowy reverses that pattern with a black bill and yellow feet."),
        Pair(first: "mourning-dove", second: "eurasian-collared-dove",
             shared: "Both have soft brown-gray plumage and a small head. Check where the black markings sit.",
             takeaway: "Look for black wing spots on Mourning Dove. Adult Eurasian Collared-Dove has plain wings and a black half-collar."),
        Pair(first: "red-breasted-nuthatch", second: "white-breasted-nuthatch",
             shared: "Both have blue-gray backs and can climb headfirst down tree trunks.",
             takeaway: "Red-breasted has a dark eye stripe and warm breast. White-breasted has a much plainer white face and chest.")
    ]
    static func pair(for id: String) -> Pair? { pairs.first { $0.first == id || $0.second == id } }

    // Relative to the fitted photo. A missing clue uses a labelled reference photo.
    struct Mark: Decodable {
        let feature: String
        let x, y, diameter: CGFloat
        let note: String
    }

    struct Comparison {
        let pair: Pair
        let actual, alternative: PerchCatalog.Bird.Photo
        let actualMark, alternativeMark: Mark
    }
    // Keep these questions in sync with the browser's feedback.js.
    private static let prompts: [String: [String: String]] = [
        "song-sparrow": ["Breast": "Do separate streaks continue down the breast, or is it plain below the throat?", "Face": "Trace the cheek. How strong are the dark stripes around it?"],
        "purple-finch": ["Face": "Compare the eyebrow and cheek pattern, especially on brown birds.", "Color": "On a male, how far does the red extend beyond the head?"],
        "downy-woodpecker": ["Bill": "Use the head as a ruler. How far does the bill project?", "Wings": "Compare the wing markings, then confirm with the bill in profile."],
        "coopers-hawk": ["Head": "Does the head look rounded or flatter across the top?", "Chest": "Compare the chest pattern, then check the head shape too."],
        "great-egret": ["Bill": "Check the bill color before comparing size.", "Legs": "Follow the legs down. Can you see the color of the feet?"],
        "mourning-dove": ["Wing": "Are there dark spots on the folded wing?", "Neck": "Look around the back of the neck for a half-collar."],
        "red-breasted-nuthatch": ["Face": "Does a dark stripe run through the eye?", "Breast": "Compare the breast color with the pale areas of the face."],
        "eurasian-blue-tit": ["Crown": "Does the cap look blue or like part of a black hood?", "Breast": "Trace the dark pattern from the chin toward the belly."],
        "common-wood-pigeon": ["Neck": "Look for a white neck patch. Young birds may lack it.", "Eye": "Compare the iris color, then check the neck."],
        "eurasian-coot": ["Shield": "What color is the shield just above the bill?", "Bill": "Is the bill one color, or does the tip contrast?"],
        "goldcrest": ["Face": "Look below the crown. Is there a bold stripe through the eye?", "Crown": "Follow the edge of the cap down to the eyebrow."],
        "carrion-crow": ["Nape": "Compare the back of the neck with the rest of the head.", "Eye": "Does the iris stand out against the dark face?"],
        "eurasian-curlew": ["Head": "How bold are the stripes across the head?", "Bill": "Does the bill curve evenly or bend more near the tip?"],
    ]
    private static let axes: [(Set<String>, String)] = [
        (["bill", "beak", "bills"], "Compare the bill’s shape and size against the head."),
        (["breast", "chest", "belly", "underparts"], "Follow the pattern from the throat down the breast."),
        (["eye", "eyes", "eyebrow", "mask", "face", "cheek"], "Trace the markings around the eye and cheek."),
        (["wings", "wing", "wingbars"], "Look for contrasting bars or patches on the folded wing."),
        (["tail", "undertail", "rump"], "Compare the shape and markings at the tail."),
        (["crown", "crest", "head", "hood"], "Compare the outline and pattern on top of the head."),
        (["legs", "feet"], "Compare the length and color of the legs."),
    ]

    static func matchingFeature(_ image: PerchCatalog.Bird.Photo, other: PerchCatalog.Bird,
                                selected: String?, misses: Int) -> String? {
        let shared = (image.guideMarks ?? []).map(\.feature).filter { name in
            other.photos.contains { photo in
                photo.detailOnly != true && photo.guideMarks?.contains { $0.feature == name } == true
            }
        }
        if let selected { return shared.contains(selected) ? selected : nil }
        return shared.isEmpty ? nil : shared[max(0, misses - 1) % shared.count]
    }

    static func sightHints(_ bird: PerchCatalog.Bird, options: [PerchCatalog.Bird],
                           mistakes: [String: Int]) -> [String] {
        let rival = options.filter { $0.id != bird.id && (mistakes[$0.id] ?? 0) > 0 }
            .max { (mistakes[$0.id] ?? 0) < (mistakes[$1.id] ?? 0) }
        func words(_ cue: String) -> Set<String> {
            Set(cue.lowercased().split { !$0.isLetter }.map(String.init))
        }
        let relevant = axes.filter { !$0.0.isDisjoint(with: words(bird.fieldCue)) }
        let shared = relevant.filter { !$0.0.isDisjoint(with: words(rival?.fieldCue ?? "")) }
        let pool = shared.isEmpty ? relevant : shared
        let count = max(0, mistakes[rival?.id ?? ""] ?? 0)
        let first = pool.isEmpty ? "Start with the outline. Compare the proportions of the head, body and tail." : pool[count % pool.count].1
        return [first, bird.fieldCue]
    }

    static func focusPrompt(_ bird: PerchCatalog.Bird, other: PerchCatalog.Bird,
                            comparison: Comparison?, misses: Int) -> String? {
        if let comparison, let prompt = prompts[comparison.pair.first]?[comparison.actualMark.feature] { return prompt }
        func words(_ cue: String) -> Set<String> {
            Set(cue.lowercased().split { !$0.isLetter }.map(String.init))
        }
        let a = words(bird.fieldCue), b = words(other.fieldCue)
        let common = axes.filter { !$0.0.isDisjoint(with: a) && !$0.0.isDisjoint(with: b) }
        let step = max(0, misses - 1)
        if step < common.count { return common[step].1 }
        let parts = ["bill", "beak", "eyes", "eye", "eyebrow", "mask", "cheek", "face", "crown", "crest", "head", "throat", "nape", "neck", "chin", "breast", "chest", "belly", "wing", "wings", "tail", "rump", "legs", "feet", "back", "flank", "flanks", "underparts", "stripe", "spots", "streaks", "pattern", "silhouette", "shape", "size"]
        func part(_ words: Set<String>) -> String? {
            let matches = parts.filter { words.contains($0) }
            return matches.isEmpty ? nil : matches[step % matches.count]
        }
        if let left = part(a), let right = part(b), left != right {
            return step % 2 == 1
                ? "Start with the \(right) on \(other.name). Then check the \(left) on \(bird.name)."
                : "Check the \(left) on \(bird.name) and the \(right) on \(other.name)."
        }
        return common.isEmpty ? nil : common[step % common.count].1
    }

    static func compare(_ bird: PerchCatalog.Bird, photo: PerchCatalog.Bird.Photo,
                        with choice: PerchCatalog.Bird, feature requested: String? = nil, misses: Int = 0) -> Comparison? {
        guard let pair = pair(for: bird.id), pair.other(bird.id) == choice.id else { return nil }
        let names = features(for: bird).filter { features(for: choice).contains($0) }
        var feature = requested
        if feature == nil, misses > 1, !names.isEmpty {
            let initial = photo.primaryMark ?? bird.photos.compactMap(\.primaryMark).first
            let start = initial.flatMap { names.firstIndex(of: $0.feature) } ?? 0
            feature = names[(start + misses - 1) % names.count]
        }
        func find(_ image: PerchCatalog.Bird.Photo, _ feature: String?) -> Mark? {
            guard let feature = feature else { return image.primaryMark }
            return image.guideMarks?.first { $0.feature == feature }
        }
        for image in [photo] + bird.photos {
            guard let mark = find(image, feature) else { continue }
            let matches = choice.photos.filter { find($0, mark.feature) != nil }
            let reference = matches.first { $0.variantLabel?.lowercased() == image.variantLabel?.lowercased() } ?? matches.first
            if let reference = reference, let other = find(reference, mark.feature) {
                return Comparison(pair: pair, actual: image, alternative: reference,
                                  actualMark: mark, alternativeMark: other)
            }
        }
        return nil
    }

    static func features(for bird: PerchCatalog.Bird) -> [String] {
        return Set(bird.photos.flatMap { $0.guideMarks?.map(\.feature) ?? [] }).sorted()
    }
}

// A picker and a future map can both select the same stable region ID.
// Periods are keyed by first month, independent of hemisphere and display names.
nonisolated struct PerchAtlas: Decodable {
    struct Region: Decodable, Identifiable {
        let id, name, country: String
        let latitude, longitude: Double
        let place: Int
        let periods: [String: [String]]
    }
    struct Focus: Decodable {
        let start, end: Double
        let low, high, activity: Int

        var hint: String {
            let band = low == high ? String(format: "%.1f", Double(low)/1000) :
                String(format: "%.1f–%.1f", Double(low)/1000, Double(high)/1000)
            return band + " kHz · " + (activity >= 70 ? "Listen for sustained sound" : "Listen for gaps between bursts")
        }

        // Compare the two band edges and the fraction of the excerpt containing sound.
        func similarity(_ other: Focus) -> Int {
            let edges = abs(low - other.low) + abs(high - other.high)
            return max(0, 20 - edges / 200 - abs(activity - other.activity) / 5)
        }

        func drill(_ b: Focus) -> (prompt: String, answer: String)? {
            let delta = (low + high - b.low - b.high) / 2
            if abs(delta) >= 400 {
                return ("Which highlight has the higher frequency band?", delta > 0 ? "A" : "B")
            }
            if abs(activity - b.activity) >= 15 {
                return ("Which highlight has more gaps between sounds?", activity < b.activity ? "A" : "B")
            }
            return nil
        }

        func compare(_ b: Focus) -> String {
            let delta = (low + high - b.low - b.high) / 2
            if abs(delta) >= 400 {
                return "Listen for the higher band in " + (delta > 0 ? "A" : "B") + ". Trace the brightest notes in each highlighted phrase."
            }
            if abs(activity - b.activity) >= 15 {
                return "Similar pitch bands. Listen for more space between sounds in " + (activity < b.activity ? "A" : "B") + "."
            }
            return "These phrases have similar energy patterns. Slow both down and compare how each note starts and ends."
        }
    }

    struct Recording: Decodable {
        let focus: Focus?
        let artist, title, license: String
        let source, terms: URL
        let file, kind, region: String?
    }
    struct Filter: Codable {
        var region = ""
        var period = 0
        var habitat = ""

        func month(at date: Date) -> Int {
            if period != 0 { return period }
            let month = Calendar(identifier: .gregorian).component(.month, from: date)
            return month < 3 ? 12 : month / 3 * 3
        }
    }

    struct Taxon: Decodable {
        let name, family: String
        let related: Bool?
    }
    let taxonomy: [String: Taxon]?
    let continentalLists: [String: [String: [String]]]?
    let continents: [String: [String]]?
    var countries: [Region] { regions.filter { $0.country == $0.id } }
    func coverage(_ id: String) -> [Region] {
        regions.filter { $0.periods.values.contains { $0.contains(id) } }
    }
    let regions: [Region]
    let habitats: [String: [String]]
    var recordings: [String: Recording]
    var alternates: [String: [Recording]]?

    func playableAtlas() -> Self {
        let held: Set<String> = ["iNaturalist sound 1266073", "iNaturalist sound 1585893", "iNaturalist sound 2259601"]
        var result = self
        for id in recordings.keys {
            let usable = tracks(id).filter { !held.contains($0.title) }
            result.recordings[id] = usable.first
            result.alternates?[id] = usable.count > 1 ? Array(usable.dropFirst()) : nil
        }
        return result
    }

    func comparison(for bird: PerchCatalog.Bird, in pool: [PerchCatalog.Bird], progress: PerchProgress) -> PerchCatalog.Bird? {
        let a = recordings[bird.id]?.focus
        func score(_ other: PerchCatalog.Bird) -> Int {
            let misses = (progress.confusions?[bird.id]?[other.id] ?? 0) + (progress.confusions?[other.id]?[bird.id] ?? 0)
            let similarity = recordings[other.id]?.focus.flatMap { a?.similarity($0) } ?? 0
            return min(10, misses) * 30 + similarity + (bird.groupId == other.groupId ? 3 : 0)
        }
        return pool.filter { recordings[$0.id] != nil && FieldGuide.taxon($0.id) != FieldGuide.taxon(bird.id) }
            .max { score($0) < score($1) }
    }

    // Input is already scoped to the chosen habitat, period, region and practice mode.
    func recommendations(_ deck: PerchCatalog, filter: Filter, history: PerchProgress, now: Date = Date()) -> [PerchCatalog.Bird] {
        guard !filter.region.isEmpty else { return [] }
        let focus = PerchCatalog.regionalFocus(deck.birds, progress: history)
        let unseen = focus.filter { history.scores[$0.id] == nil }
        let additions = seasonalAdditions(PerchCatalog(birds: focus, groups: []), filter: filter, now: now)?.birds ?? []
        guard let arrival = additions.first(where: { history.scores[$0.id] == nil }) else { return Array(unseen.prefix(3)) }
        return [arrival] + unseen.filter { $0.id != arrival.id }.prefix(2)
    }

    func regionalTarget(_ eligible: [PerchCatalog.Bird], filter: Filter, history: PerchProgress, count: Int, now: Date) -> PerchCatalog.Bird? {
        // Give seasonal arrivals an occasional turn only inside an already scheduled discovery slot.
        if count % 4 == 3, !eligible.isEmpty, eligible.allSatisfy({ history.scores[$0.id] == nil }),
           let arrivals = seasonalAdditions(PerchCatalog(birds: eligible, groups: []), filter: filter, now: now),
           !arrivals.birds.isEmpty {
            return PerchCatalog.regionalPick(arrivals.birds, progress: history, now: now, clock: count)
        }
        return PerchCatalog.regionalPick(eligible, progress: history, now: now, clock: count)
    }

    func tracks(_ id: String) -> [Recording] {
        guard let first = recordings[id] else { return [] }
        return [first] + (alternates?[id] ?? [])
    }

    static func load() throws -> PerchAtlas {
        guard let url = Bundle.main.url(forResource: "atlas", withExtension: "json", subdirectory: "perch") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    // The supplied deck is already filtered by region, season, habitat and skill.
    func seasonalAdditions(_ deck: PerchCatalog, filter: Filter, now: Date = Date()) -> PerchCatalog? {
        guard !filter.region.isEmpty else { return nil }
        let month = filter.month(at: now)
        let prior = String(month == 3 ? 12 : month - 3)
        let area = regions.first { $0.id == filter.region }
        guard let list = area?.periods[prior] ?? continentalLists?[filter.region]?[prior] else { return nil }
        let previous = Set(list)
        return PerchCatalog(birds: deck.birds.filter { !previous.contains($0.id) }, groups: deck.groups)
    }

    func selection(_ deck: PerchCatalog, filter: Filter, byEar: Bool, now: Date = Date()) -> PerchCatalog {
        let ordered: [PerchCatalog.Bird]
        if filter.region.isEmpty {
            ordered = deck.birds
        } else {
            let region = regions.first { $0.id == filter.region }
            let month = String(filter.month(at: now))
            let ids = region?.periods[month] ?? continentalLists?[filter.region]?[month] ?? []
            let index = Dictionary(uniqueKeysWithValues: deck.birds.map { ($0.id, $0) })
            ordered = ids.compactMap { index[$0] }
        }
        let matches = ordered.filter { bird in
            (!byEar || recordings[bird.id] != nil) &&
                (filter.habitat.isEmpty || habitats[bird.id]?.contains(filter.habitat) == true)
        }
        return PerchCatalog(birds: matches, groups: deck.groups)
    }
}

nonisolated enum ChallengeStage: String, CaseIterable {
    case partial = "Partial view"
    case detail = "Close-up"
    case silhouette = "Silhouette"

    var hint: String {
        switch self {
        case .partial: return "Use the visible colors and feather patterns."
        case .detail: return "Study the shape and edges of this field mark."
        case .silhouette: return "Compare the bill, posture, wings and tail."
        }
    }
}

// The two skills keep independent review clocks. The session tracks only this
// run, so leaving early never discards a completed answer or records a skip.
// A fixed route with adaptive recall at habitat boundaries. IDs persist across releases.
nonisolated struct BirdingTrail {
    struct Habitat: Decodable {
        let id, name, tip, symbol: String
        let birds: [String]
    }

    struct Step {
        let habitat: Habitat
        let stage: Int
        let index: Int
        var key: String { "trail:v1:\(habitat.id):\(stage)" }
        var title: String { ["First sightings", "New neighbors", "Field check"][stage] }
        var count: Int { stage < 2 ? 4 : index == 2 ? 8 : 10 }
        var goal: Int { (count * 3 + 3) / 4 }

        func best(_ record: PerchProgress) -> Int { record.badgeFacts?[key] ?? 0 }
        func finish(_ record: inout PerchProgress, correct: Int, total: Int) {
            guard total == count, correct <= total, correct > best(record) else { return }
            if record.badgeFacts == nil { record.badgeFacts = [:] }
            record.badgeFacts?[key] = correct
        }
    }

    enum Destination: Equatable {
        case retry, replay, lesson, unit, finish
    }

    func destination(_ step: Step, correct: Int, total: Int, previouslyPassed: Bool) -> Destination {
        if previouslyPassed { return .replay }
        guard total == step.count, correct >= step.goal else { return .retry }
        if step.index + 1 == steps.count { return .finish }
        return step.stage == 2 ? .unit : .lesson
    }

    static let course = BirdingTrail((try? PerchCatalog.load("birdingTrail")) ?? [])
    let habitats: [Habitat]
    let steps: [Step]

    init(_ habitats: [Habitat]) {
        self.habitats = habitats
        steps = habitats.enumerated().flatMap { i, habitat in
            (0..<3).map { Step(habitat: habitat, stage: $0, index: i * 3 + $0) }
        }
    }

    func current(_ record: PerchProgress) -> Int {
        steps.firstIndex { $0.best(record) < $0.goal } ?? steps.count
    }

    func targets(_ step: Step, deck: PerchCatalog, record: PerchProgress) -> [PerchCatalog.Bird] {
        let lookup = Dictionary(uniqueKeysWithValues: deck.birds.map { ($0.id, $0) })
        var ids = step.habitat.birds
        if step.stage < 2 {
            ids = Array(ids.dropFirst(step.stage * 4).prefix(4))
        } else if step.index > 2 {
            // Bring back low-accuracy birds from earlier habitats, with stable ties for previews.
            let older = habitats.prefix(step.index / 3).flatMap(\.birds)
            ids += older.sorted { (record.scores[$0]?.accuracy ?? 0) < (record.scores[$1]?.accuracy ?? 0) }.prefix(2)
        }
        return ids.compactMap { lookup[$0] }
    }

    func lesson(_ index: Int, deck: PerchCatalog, record: PerchProgress) -> PerchLesson? {
        guard steps.indices.contains(index), index <= current(record) else { return nil }
        let step = steps[index], pool = targets(step, deck: deck, record: record)
        guard pool.count == step.count, Set(pool.map { FieldGuide.taxon($0.id) }).count == step.count,
              pool.allSatisfy({ !$0.photos.isEmpty }) else { return nil }
        let questions = pool.shuffled().map { bird in
            let others = pool.filter { $0.id != bird.id }.shuffled()
            let photos = bird.photos.shuffled().sorted { ($0.detailOnly != true) && $1.detailOnly == true }
            return PerchCatalog.Question(bird: bird, options: ([bird] + others.prefix(3)).shuffled(),
                photos: Array(photos.prefix(max(1, min(3, record.imageCount)))), review: false)
        }
        return PerchLesson(length: questions.count, photos: deck, sounds: .init(birds: [], groups: []),
                           trail: step, trailQuestions: questions, trailReplay: step.index < current(record))
    }
}

nonisolated struct PerchLesson {
    struct Result {
        let bird: PerchCatalog.Bird
        let heard: Bool
        let choice: String
        let improved: Bool
        let unsure: Bool
        var testedPhoto: PerchCatalog.Bird.Photo? = nil
        var hit: Bool { bird.id == choice }
    }
    let length: Int
    let photos: PerchCatalog
    let sounds: PerchCatalog
    var challenges: [PerchCatalog.Question] = []
    var trail: BirdingTrail.Step?
    var trailQuestions: [PerchCatalog.Question] = []
    var trailReplay = false
    var trailDestination: BirdingTrail.Destination? {
        guard let trail else { return nil }
        return BirdingTrail.course.destination(trail, correct: results.filter(\.hit).count,
                                               total: results.count, previouslyPassed: trailReplay)
    }

    static func challenge(_ deck: PerchCatalog) -> PerchLesson? {
        // Reserve the scarcer silhouettes first. Never repeat a target within a run.
        let shapes = deck.birds.filter { $0.photos.contains { ($0.silhouette?.count ?? 0) >= 6 } }
        var reserved = Set<String>()
        func pick(_ birds: [PerchCatalog.Bird], count: Int) -> [PerchCatalog.Bird] {
            var selection: [PerchCatalog.Bird] = []
            for bird in birds.shuffled() where reserved.insert(FieldGuide.taxon(bird.id)).inserted {
                selection.append(bird)
                if selection.count == count { break }
            }
            return selection
        }
        let final = pick(shapes, count: 3)
        let marked = deck.birds.filter { $0.photos.contains { $0.primaryMark != nil } }
        let first = pick(marked, count: 6)
        guard first.count == 6, final.count == 3 else { return nil }
        let targets = first + final
        var questions: [PerchCatalog.Question] = []
        for (i, bird) in targets.enumerated() {
            let stage = ChallengeStage.allCases[i/3]
            let outline = stage == .silhouette
            let photos = bird.photos.filter { outline ? ($0.silhouette?.count ?? 0) >= 6 : $0.primaryMark != nil }
            guard let image = photos.randomElement() else { return nil }
            let pool = outline ? shapes : deck.birds
            var seen = Set([FieldGuide.taxon(bird.id)])
            var choices = pool.shuffled().filter { seen.insert(FieldGuide.taxon($0.id)).inserted }
            if outline {
                // Similar species can be indistinguishable without plumage.
                choices.removeAll { $0.groupId == bird.groupId }
            } else if stage == .detail {
                choices.sort { $0.groupId == bird.groupId && $1.groupId != bird.groupId }
            }
            guard choices.count >= 3 else { return nil }
            questions.append(.init(bird: bird, options: ([bird] + choices.prefix(3)).shuffled(),
                                   photos: [image], review: false, challenge: stage))
        }
        return PerchLesson(length: questions.count, photos: deck,
                           sounds: PerchCatalog(birds: [], groups: []), challenges: questions)
    }
    var regional = false
    var results: [Result] = []
    var skipped = Set<String>()
    var complete: Bool { results.count >= length }
    var nextIsAudio: Bool {
        results.count % 3 == 2 && sounds.birds.filter { !skipped.contains($0.id) }.count >= 2
    }
    func next(visual: PerchProgress, hearing: PerchProgress, now: Date = Date(), atlas: PerchAtlas? = nil) -> PerchCatalog.Question? {
        guard !complete else { return nil }
        if trail != nil { return trailQuestions[results.count] }
        if !challenges.isEmpty { return challenges[results.count] }
        let byEar = nextIsAudio
        let deck = byEar ? PerchCatalog(birds: sounds.birds.filter { !skipped.contains($0.id) }, groups: sounds.groups) : photos
        let record = byEar ? hearing : visual
        let history = results.filter { $0.heard == byEar }
        let recent = Set(results.suffix(3).map { FieldGuide.taxon($0.bird.id) })
        let previous = results.last.map { FieldGuide.taxon($0.bird.id) }
        let focus = regional ? PerchCatalog.regionalFocus(deck.birds, progress: record) : deck.birds
        let available = PerchCatalog.withDue(deck.birds, focus: focus, progress: record, now: now)
        let eligible = available.filter { FieldGuide.taxon($0.id) != previous }
        let unused = eligible.filter { !recent.contains(FieldGuide.taxon($0.id)) }
        let count = record.count
        let fallback = eligible.isEmpty ? available : eligible
        let pool = PerchCatalog.rotation(unused.isEmpty ? fallback : unused, record, now: now, count: count, lesson: true)
        let due = pool.filter { record.isDue($0.id, now: now, count: count) }
        let hard = history.suffix(5).filter { $0.hit && !$0.unsure }.count >= 4
        let plumage = !byEar && (hard || results.count % 5 == 3)
        let variants = pool.filter { $0.photos.contains(where: \.challenge) }
        let candidates = due.isEmpty && plumage && !variants.isEmpty ? variants : pool
        let adaptive = regional ? (atlas?.regionalTarget(pool, filter: visual.localFilter ?? .init(), history: record, count: count, now: now) ?? PerchCatalog.regionalPick(pool, progress: record, now: now, clock: count)) : nil
        guard let target = adaptive ?? candidates.randomElement() else { return nil }
        var settings = record
        settings.groups = []
        settings.easy = visual.easy || (!hard && record.difficulty(target.id) == .beginner && record.scores[target.id] == nil)
        guard let q = deck.question(settings, previous: nil, now: now, target: target, regional: regional, hearing: byEar, atlas: atlas) else { return nil }
        let simplify = settings.easy && due.isEmpty && q.options.count == 4
        let options = simplify ? ([target] + q.options.filter { $0.id != target.id }.prefix(2)).shuffled() : q.options
        return .init(bird: target, options: options, photos: q.photos, review: q.review, adaptiveStage: q.adaptiveStage, difficulty: q.difficulty)
    }
}

// Unit sphere with a camera on +Z and a vertical field of view of 40 degrees.
nonisolated struct PerchGlobeFrame {
    struct Land: Decodable {
        let id: String
        let rings: [[[Double]]]
    }
    var longitude: Double
    var latitude: Double
    var distance: Double
    static let slope = tan(Double.pi / 9)

    func project(_ point: [Double]) -> (x: Double, y: Double, z: Double) {
        let lon = point[0] * .pi / 180 - longitude
        let lat = point[1] * .pi / 180
        let forward = cos(lat) * cos(lon)
        return (cos(lat) * sin(lon),
                cos(latitude) * sin(lat) - sin(latitude) * forward,
                sin(latitude) * sin(lat) + cos(latitude) * forward)
    }

    static func fit(_ land: Land, aspect: Double) -> Self? {
        let points = land.rings.flatMap { $0 }.filter { $0.count == 2 }
        guard let origin = points.first else { return nil }
        // Unwrap islands on either side of the date line before finding the center.
        let lon = points.map { origin[0] + ($0[0] - origin[0]).remainder(dividingBy: 360) }
        let lat = points.map { $0[1] }
        var frame = Self(longitude: (lon.min()! + lon.max()!) * .pi / 360,
                         latitude: (lat.min()! + lat.max()!) * .pi / 360, distance: 3)
        for pass in 0...3 {
            let view = points.map(frame.project)
            // Leave an inset around the silhouette and keep all vertices on the visible hemisphere.
            frame.distance = view.reduce(1.014) { distance, p in
                let extent = max(abs(p.x) / max(0.1, aspect), abs(p.y))
                return max(distance, p.z + extent / (slope * 0.82), 1.01 / max(0.1, p.z))
            }
            if pass == 3 { break }
            let xs = view.map { $0.x / (frame.distance - $0.z) }
            let ys = view.map { $0.y / (frame.distance - $0.z) }
            let scale = (frame.distance - 1) / 2
            frame.longitude += (xs.min()! + xs.max()!) * scale / max(0.3, cos(frame.latitude))
            frame.latitude += (ys.min()! + ys.max()!) * scale
        }
        return frame
    }
}


// Page ranges are always valid, even during a filter change.
nonisolated struct PerchResultsPage {
    static let size = 12
    let index: Int
    let count: Int
    let range: Range<Int>

    init(total: Int, requested: Int) {
        count = max(1, (total + Self.size - 1) / Self.size)
        index = min(max(0, requested), count - 1)
        let start = index * Self.size
        range = start..<min(total, start + Self.size)
    }
}

nonisolated struct PerchMapPatch {
    static let columns = 384
    static let rows = 192
    let x: Range<Int>
    let y: Range<Int>

    // Snap to whole mesh cells so the patch and globe share boundary vertices.
    // Split at the date line instead of stretching the edge of a texture.
    static func visible(longitude: Double, latitude: Double, halfHeight: Double, aspect: Double) -> [Self] {
        guard halfHeight > 0, aspect > 0 else { return [] }
        let step = Double.pi / Double(rows)
        let top = max(0, Int(floor((.pi / 2 - latitude - halfHeight) / step)))
        let bottom = min(rows, Int(ceil((.pi / 2 - latitude + halfHeight) / step)))
        guard top < bottom else { return [] }
        let rowsInView = top..<bottom
        let width = halfHeight * aspect / max(0.01, cos(abs(latitude) + halfHeight))
        if top == 0 || bottom == rows || width >= .pi {
            return [Self(x: 0..<columns, y: rowsInView)]
        }
        let left = Int(floor((longitude + .pi - width) / step))
        let right = Int(ceil((longitude + .pi + width) / step))
        if left < 0 {
            return [Self(x: (left + columns)..<columns, y: rowsInView), Self(x: 0..<right, y: rowsInView)]
        }
        if right > columns {
            return [Self(x: left..<columns, y: rowsInView), Self(x: 0..<(right - columns), y: rowsInView)]
        }
        return [Self(x: left..<right, y: rowsInView)]
    }
}

// A single revision travels from the website to disk to the UI. Never mix an
// atlas or media allowlist from a failed download with a working catalog.
import CryptoKit

nonisolated struct BirdBrainLibrary: Decodable {
    let version: Int
    let catalog: PerchCatalog
    let atlas: PerchAtlas
    let media: [String: String]

    static func bundled() throws -> Self {
        guard let url = Bundle.main.url(forResource: "media-v1", withExtension: "json", subdirectory: "perch") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return Self(version: 1, catalog: try PerchCatalog.load("catalog"), atlas: try PerchAtlas.load(),
                    media: try JSONDecoder().decode([String:String].self, from: Data(contentsOf: url)))
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func verified(_ bytes: Data, revision: String) throws -> Self {
        let invalid = URLError(.cannotDecodeContentData)
        guard digest(bytes) == revision else { throw invalid }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let library = try decoder.decode(Self.self, from: bytes)
        let deck = library.catalog, atlas = library.atlas
        let ids = Set(deck.birds.map(\.id))
        guard library.version == 1, ids.count == deck.birds.count, ids.count >= 4,
              !deck.groups.isEmpty, !atlas.regions.isEmpty,
              Set(deck.groups.map(\.id)).count == deck.groups.count,
              Set(atlas.regions.map(\.id)).count == atlas.regions.count else { throw invalid }
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        let paths = try NSRegularExpression(pattern: #"^(photos/[0-9a-f]{32}\.webp|clips/[a-zA-Z0-9_-]+\.m4a)\z"#)
        for (key, hash) in library.media {
            guard hash.utf8.count == 64, hash.unicodeScalars.allSatisfy(hex.contains),
                  paths.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil else { throw invalid }
        }
        var files = Set<String>()
        for bird in deck.birds {
            guard !bird.id.isEmpty, bird.photos.contains(where: { $0.detailOnly != true }) else { throw invalid }
            for photo in bird.photos {
                guard files.insert(photo.file).inserted, library.media["photos/" + photo.file] != nil else { throw invalid }
                for mark in photo.guideMarks ?? [] {
                    guard (0...1).contains(mark.x), (0...1).contains(mark.y),
                          mark.diameter > 0, mark.diameter <= 1 else { throw invalid }
                }
            }
        }
        for id in atlas.recordings.keys {
            for track in atlas.tracks(id) {
                guard library.media["clips/" + (track.file ?? id) + ".m4a"] != nil else { throw invalid }
            }
        }
        return library
    }
}

actor BirdBrainUpdates {
    static let shared = BirdBrainUpdates()
    private let cache: URL
    private var current: BirdBrainLibrary?
    private var revision = ""
    private var generation = 0
    private let limit = 32 * 1024 * 1024
    private let session = URLSession(configuration: .ephemeral)
    private struct Release: Decodable { let sha256: String; let size: Int }

    init(cache: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("BirdBrain/apple-v1.data")) {
        self.cache = cache
    }

    func local() throws -> BirdBrainLibrary {
        if let current { return current }
        if let data = try? Data(contentsOf: cache, options: .mappedIfSafe), data.count <= limit + 64,
           let hash = String(data: data.prefix(64), encoding: .utf8),
           let library = try? BirdBrainLibrary.verified(Data(data.dropFirst(64)), revision: hash) {
            current = library
            revision = hash
            return library
        }
        let initial = try BirdBrainLibrary.bundled()
        current = initial
        return initial
    }

    private func download(_ name: String, maxBytes: Int) async throws -> Data {
        let root = URL(string: "https://cearaworld.com/perch/apple-v1/")!
        let request = URLRequest(url: root.appendingPathComponent(name), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: name == "latest.json" ? 6 : 40)
        let (url, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: url) }
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxBytes else {
            throw URLError(.badServerResponse)
        }
        return try Data(contentsOf: url)
    }

    func refresh() async throws -> BirdBrainLibrary? {
        try await refresh { name, limit in try await self.download(name, maxBytes: limit) }
    }

    func refresh(fetch: @Sendable (String, Int) async throws -> Data) async throws -> BirdBrainLibrary? {
        generation += 1
        let request = generation
        let release = try JSONDecoder().decode(Release.self, from: await fetch("latest.json", 1024))
        let hash = release.sha256
        guard hash.utf8.count == 64, hash.allSatisfy({ "0123456789abcdef".contains($0) }),
              (1...limit).contains(release.size) else { throw URLError(.badServerResponse) }
        guard hash != revision, request == generation else { return nil }
        let data = try await fetch(hash + ".json", release.size)
        try Task.checkCancellation()
        guard request == generation else { return nil }
        guard data.count == release.size else { throw URLError(.badServerResponse) }
        let next = try BirdBrainLibrary.verified(data, revision: hash)
        try Task.checkCancellation()
        // Persist the digest and payload together so an interrupted write leaves the last good copy intact.
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (Data(hash.utf8) + data).write(to: cache, options: .atomic)
        current = next
        revision = hash
        return next
    }
}

/// Derive rewards from the same profile history as the scheduler. No extra reward ledger.
nonisolated struct BirdMissions {
    struct Goal: Identifiable {
        let id, title, symbol: String
        let count: Int
        let levels: [Int]
        var unit = ""
        var earnedAt: Date?
        var tier: Int { levels.filter { count >= $0 }.count }
        var target: Int { levels.first { $0 > count } ?? levels.last! }
        var complete: Bool { count >= target }
        var fraction: Double { min(1, Double(count) / Double(target)) }
    }
    static let trips: [(name: String, group: String)] = [
        ("Winter Wings", "ducks-geese-and-swans"),
        ("Birds of Prey", "hawks-kites-eagles-and-allies"),
        ("Spring Migration", "wood-warblers"),
        ("Dawn Chorus", "thrushes"),
        ("Tropical Colors", "parrots"),
        ("Coastal Birds", "plovers-sandpipers-and-allies"),
        ("Summer Skies", "swifts-and-hummingbirds"),
        ("River Watch", "pelicans-herons-ibises-and-allies"),
        ("Forest Rhythms", "woodpeckers"),
        ("Moonlit Flight", "owls"),
        ("Clever Corvids", "jays-magpies-and-crows"),
        ("Winter Finches", "finches-and-allies")
    ]
    static let titles = ["Fledgling","Birdwatcher","Observer","Field Birder","Naturalist","Field Expert","Ornithologist","Master Birder"]
    static let ranksAt = [0,10,25,50,100,250,500,1000]
    let mastered, expeditionCount, month: Int
    let awards: [String]
    var tier: Int { Self.ranksAt.filter { mastered >= $0 }.count - 1 }
    var title: String { Self.titles[tier] }
    var nextRank: Int? { Self.ranksAt.first { $0 > mastered } }
    var expedition: (name: String, group: String) { Self.trips[month-1] }
    let quests, badges: [Goal]
    let week: [Bool]
    let weekday, streak: Int
    var days: Int { week.filter { $0 }.count }

    init(_ birds: [PerchCatalog.Bird], sight: PerchProgress, ear: PerchProgress, now: Date) {
        let calendar = Calendar(identifier: .gregorian)
        let index = (calendar.component(.weekday, from: now) + 5) % 7
        weekday = index
        streak = sight.dayStreak(now, including: ear)
        let active = Set((sight.daily ?? [:]).compactMap { $0.value.total > 0 ? $0.key : nil })
            .union((ear.daily ?? [:]).compactMap { $0.value.total > 0 ? $0.key : nil })
        week = (0..<7).map { offset in
            guard offset <= index, let date = calendar.date(byAdding: .day, value: offset-index, to: now) else { return false }
            return active.contains(PerchProgress.dayKey(date))
        }
        let key = PerchProgress.dayKey(now)
        let seen = Set(sight.scores.compactMap { $0.value.correct > 0 ? $0.key : nil })
        let heard = Set(ear.scores.compactMap { $0.value.correct > 0 ? $0.key : nil })
        let hits = Set((sight.lastCorrectDay ?? [:]).compactMap { $0.value == key ? $0.key : nil })
            .union((ear.lastCorrectDay ?? [:]).compactMap { $0.value == key ? $0.key : nil })
        let groups = Set(birds.lazy.filter { hits.contains($0.id) }.map { $0.groupId })
        let audio = ear.activity(now).total
        quests = [
            Goal(id: "goal", title: "Daily goal", symbol: "target", count: sight.activity(now).total + audio, levels: [sight.goal]),
            Goal(id: "identify", title: "Identify 3 species", symbol: "eye", count: hits.count, levels: [3]),
            calendar.component(.day, from: now).isMultiple(of: 2)
                ? Goal(id: "ear", title: "Try 2 by ear", symbol: "waveform", count: audio, levels: [2])
                : Goal(id: "groups", title: "Identify 3 groups", symbol: "leaf", count: groups.count, levels: [3])
        ]
        var book = sight.badgeFacts ?? [:]
        for (key, value) in ear.badgeFacts ?? [:] {
            let prior = book[key] ?? value
            book[key] = key.hasPrefix("at:") ? min(prior, value) : max(prior, value)
        }
        for mode in [sight, ear] {
            for id in mode.scores.keys where mode.mastery(id) == .mastered { book["master:"+id] = 1 }
        }
        var totals: [String: Int] = [:]
        for key in book.keys {
            if let prefix = key.split(separator: ":").first { totals[String(prefix), default: 0] += 1 }
        }
        mastered = totals["master"] ?? 0
        month = calendar.component(.month, from: now)
        var counts: [String: Int] = [:]
        for key in book.keys where key.hasPrefix("trip:") {
            let parts = key.split(separator: ":")
            if parts.count == 3 { counts[String(parts[1]), default: 0] += 1 }
        }
        expeditionCount = counts["\(calendar.component(.year, from: now))-\(month)"] ?? 0
        awards = counts.filter { $0.value >= 5 }.map(\.key).sorted()
        var collection = [
            Goal(id: "sight", title: "Sharp eyes", symbol: "eye", count: seen.count, levels: [1,10,25,50,100,250,500,1000]),
            Goal(id: "sound", title: "Song finder", symbol: "waveform", count: heard.count, levels: [1,5,15,30,75,150,300]),
            Goal(id: "both", title: "Sight & sound", symbol: "sparkles", count: seen.intersection(heard).count, levels: [1,5,10,25,50,100,200]),
            Goal(id: "days", title: "Field regular", symbol: "calendar", count: active.count, levels: [3,7,14,30,60,100,365]),
            Goal(id: "flight", title: "First Flight", symbol: "paperplane.fill", count: book["flight"] ?? 0, levels: [1], unit: "completed lesson"),
            Goal(id: "fire", title: "On Fire", symbol: "flame.fill", count: book["run"] ?? 0, levels: [3, 5, 10, 15], unit: "correct in a row"),
            Goal(id: "perfect", title: "Flawless", symbol: "crown.fill", count: book["perfect"] ?? 0, levels: [1], unit: "perfect 20-question lesson"),
            Goal(id: "globe", title: "Globe Trotter", symbol: "globe.americas.fill", count: totals["area"] ?? 0, levels: [2, 3, 4, 6], unit: "continents in regional practice"),
            Goal(id: "owl", title: "Night Owl", symbol: "moon.stars.fill", count: book["owl"] ?? 0, levels: [1], unit: "lesson after 8 pm"),
            Goal(id: "early", title: "Early Bird", symbol: "sunrise.fill", count: book["early"] ?? 0, levels: [1], unit: "lesson before 8 am"),
            Goal(id: "pair", title: "Double Take", symbol: "rectangle.on.rectangle", count: totals["pair"] ?? 0, levels: [1, 3, 5, 10], unit: "mix-ups corrected on a later day"),
            Goal(id: "recall", title: "Total Recall", symbol: "arrow.counterclockwise", count: totals["recall"] ?? 0, levels: [1, 5, 10, 25], unit: "missed species recalled after a day"),
            Goal(id: "natural", title: "Naturalist", symbol: "leaf.fill", count: totals["master"] ?? 0, levels: [5, 20, 50, 100], unit: "species mastered"),
            Goal(id: "brain", title: "BirdBrain", symbol: "bird.fill", count: seen.union(heard).count, levels: [100, 250, 500, 1000], unit: "unique species identified")
        ]
        let units = ["species by sight", "species by ear", "species both ways", "active days"]
        for i in collection.indices {
            if i < units.count { collection[i].unit = units[i] }
            let goal = collection[i]
            if let stamp = book["at:\(goal.id):\(goal.tier)"] {
                collection[i].earnedAt = Date(timeIntervalSince1970: Double(stamp))
            }
        }
        badges = collection
    }

    func rewards(since old: BirdMissions) -> [String] {
        var messages = zip(badges, old.badges).compactMap { badge, prior in
            badge.tier > prior.tier ? "\(badge.title) · Level \(badge.tier)" : nil
        }
        if streak > old.streak {
            let milestone = [3, 7, 14, 30, 60, 100, 365].contains(streak) || streak.isMultiple(of: 100)
            let title = streak == 1 ? "Streak started" : "\(streak)-day streak"
            messages.insert(milestone ? "\(title) · Milestone!" : title, at: 0)
        }
        if days >= 4 && old.days < 4 { messages.append("Weekly goal reached") }
        let finished = zip(quests, old.quests).compactMap { goal, prior in
            goal.complete && !prior.complete ? goal.title : nil
        }
        if !finished.isEmpty {
            messages.append(quests.allSatisfy { $0.complete } ? "All daily quests complete" : "Quest complete · " + finished.joined(separator: " + "))
        }
        return messages
    }
}
