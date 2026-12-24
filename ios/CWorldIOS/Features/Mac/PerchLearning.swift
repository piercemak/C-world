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
        var cueHeading: String { fieldCue.prefix(1).uppercased() + fieldCue.dropFirst() }
        let photos: [Photo]
    }
    struct Family: Decodable, Identifiable {
        let id, name: String
        let speciesCount: Int
    }
    struct Post: Decodable, Identifiable {
        let slug, title, date, blurb, content: String
        var id: String { slug }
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

    enum Mode { case practice, lookalikes, mistakes }

    func candidates(_ progress: PerchProgress, mode: Mode) -> [Bird] {
        birds.filter { bird in
            switch mode {
            case .practice: return progress.groups.isEmpty || progress.groups.contains(bird.groupId)
            case .lookalikes: return FieldGuide.pair(for: bird.id) != nil
            case .mistakes: return progress.confusions?[bird.id]?.isEmpty == false
            }
        }
    }

    // The atlas supplies observation rank. Keep a nonzero chance for every
    // unseen bird even on the first question, then gradually flatten that bias.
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

    func question(_ progress: PerchProgress, previous: String?, mode: Mode = .practice,
                  now: Date = Date(), retry: Question? = nil, avoid: String? = nil, target: Bird? = nil,
                  anticipatingAnswer: Bool = false, regional: Bool = false, hearing: Bool = false) -> Question? {
        let pool = candidates(progress, mode: mode)
        let eligible = pool.count > 1 ? pool.filter { $0.id != previous } : pool
        // With multiple choices of target, the current bird is excluded.
        // Its answer advances the review clock without altering any other score.
        if anticipatingAnswer && (previous == nil || pool.count < 2) { return nil }
        let clock = progress.count + (anticipatingAnswer ? 1 : 0)
        let due = eligible.filter { progress.isDue($0.id, now: now, count: clock) }
        // In a small, fully studied deck, revisit the least recently seen bird.
        let available = eligible.filter { progress.reviews?[$0.id] == nil }
        func last(_ bird: Bird) -> Int { progress.reviews?[bird.id]?.last ?? 0 }
        let adaptive = regional && target == nil && retry == nil
            ? Self.regionalPick(eligible, progress: progress, now: now, clock: clock) : nil
        let selected = target ?? retry?.bird ?? adaptive ?? due.shuffled().min(by: { last($0) < last($1) })
            ?? available.randomElement() ?? eligible.shuffled().min(by: { last($0) < last($1) })
        guard let bird = selected, !bird.photos.isEmpty else { return nil }
        var others = birds.filter { FieldGuide.taxon($0.id) != FieldGuide.taxon(bird.id) }.shuffled()
        let pair = FieldGuide.pair(for: bird.id)?.other(bird.id)
        let mistakes = progress.confusions?[bird.id] ?? [:]
        let level = progress.difficulty(bird.id)
        let beginner = !hearing && level == .beginner && mode == .practice && retry == nil
        let targeted = beginner || mode != .practice || !progress.easy || retry != nil
        func rank(_ other: Bird) -> Int {
            if mode == .lookalikes && other.id == pair { return 5 }
            if mistakes[other.id] != nil { return 4 }
            if !beginner && pair == other.id { return 3 }
            if bird.groupId == other.groupId { return beginner ? 0 : 2 }
            return 1
        }
        if targeted {
            others.sort {
                let a = rank($0), b = rank($1)
                if a != b { return a > b }
                return (mistakes[$0.id] ?? 0) > (mistakes[$1.id] ?? 0)
            }
        }
        var seen = Set<String>()
        var options: [Bird] = []
        for candidate in others {
            if mode == .lookalikes && candidate.id != pair { continue }
            if seen.insert(FieldGuide.taxon(candidate.id)).inserted { options.append(candidate) }
            if options.count == (mode == .lookalikes ? 1 : 3) { break }
        }
        var photos = bird.photos.shuffled()
        let lastPhoto = avoid ?? progress.reviews?[bird.id]?.file
        if let index = photos.firstIndex(where: { $0.file == lastPhoto }) {
            photos.append(photos.remove(at: index))
        }
        let usable = photos.filter { $0.detailOnly != true }
        let fresh = usable.filter { $0.file != lastPhoto }
        let availablePhotos = fresh.isEmpty ? usable : fresh
        var preferred = availablePhotos.first
        var prompt: ChallengeStage?
        if !hearing && mode == .practice && retry == nil {
            if level == .beginner {
                preferred = availablePhotos.first { !$0.challenge } ?? preferred
            } else if level == .advanced || level == .expert {
                preferred = availablePhotos.first { $0.challenge } ?? preferred
                if level == .expert {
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

        func recall(at now: Date) -> Double? {
            guard let anchor, let seconds, seconds > 0 else { return nil }
            return 1 / (1 + max(0, now.timeIntervalSince(anchor)) / (9 * seconds))
        }
    }
    var easy = false
    var imageCount = 3
    var groups: Set<String> = []
    var scores: [String: Score] = [:]
    // Optional additions allow profiles saved by the original Perch build to decode.
    var reviews: [String: Review]?
    var confusions: [String: [String: Int]]?
    var daily: [String: Score]?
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

    private static func dayKey(_ date: Date) -> String {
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
        return review.due <= now || (review.after.map { (count ?? self.count) >= $0 } ?? false)
    }

    mutating func record(_ id: String, choice: String, file: String, unsure: Bool, now: Date = Date()) {
        let hit = id == choice
        if daily == nil { daily = [:] }
        daily?[Self.dayKey(now), default: Score()].add(hit)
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
        // Keep the same clock, learning steps and retention curve as learning.js.
        let level = previous?.level ?? 1
        let lapses = (previous?.lapses ?? 0) + (!hit && level >= 2 ? 1 : 0)
        let short = !hit || unsure || level == 0
        let review: Review
        if !short, let old = previous, !isDue(id, now: now, count: count - 1) {
            review = Review(level: old.level, last: count, file: file, due: old.due, after: old.after,
                            anchor: old.anchor, seconds: old.seconds, lapses: old.lapses)
        } else {
            let next = short ? (hit ? 1 : 0) : min(6, max(2, level + 1))
            let base: Double = [600, 1800, 86400, 259200, 604800, 1209600, 2592000][next]
            let forgotten = level >= 2 ? max(0, 0.9 - (previous?.recall(at: now) ?? 0.9)) : 0
            let growth = level == 6 ? max(base, (previous?.seconds ?? 0) * 1.6) : base
            let penalty = 1 + Double(min(4, lapses)) * 0.15
            let seconds = short ? base : min(15552000, (growth * (1 + min(0.5, forgotten * 2)) / penalty).rounded())
            review = Review(level: next, last: count, file: file, due: now.addingTimeInterval(seconds),
                            after: short ? count + (hit ? 6 : 3) : nil, anchor: now, seconds: seconds, lapses: lapses)
        }
        if reviews == nil { reviews = [:] }
        reviews?[id] = review
    }

    mutating func clearHistory() {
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
    static func compare(_ bird: PerchCatalog.Bird, photo: PerchCatalog.Bird.Photo,
                        with choice: PerchCatalog.Bird, feature: String? = nil) -> Comparison? {
        guard let pair = pair(for: bird.id), pair.other(bird.id) == choice.id else { return nil }
        func find(_ image: PerchCatalog.Bird.Photo, _ feature: String?) -> Mark? {
            guard let feature = feature else { return image.primaryMark }
            return image.guideMarks?.first { $0.feature == feature }
        }
        for image in [photo] + bird.photos {
            guard let mark = find(image, feature) else { continue }
            let matches = choice.photos.filter { find($0, mark.feature) != nil }
            let reference = matches.first { $0.variantLabel == image.variantLabel } ?? matches.first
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
    struct Recording: Decodable {
        let artist, title, license: String
        let source, terms: URL
        let file, kind: String?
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
    let recordings: [String: Recording]
    let alternates: [String: [Recording]]?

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
nonisolated struct PerchLesson {
    struct Result {
        let bird: PerchCatalog.Bird
        let heard: Bool
        let choice: String
        let improved: Bool
        let unsure: Bool
        var hit: Bool { bird.id == choice }
    }
    let length: Int
    let photos: PerchCatalog
    let sounds: PerchCatalog
    var challenges: [PerchCatalog.Question] = []

    static func challenge(_ deck: PerchCatalog) -> PerchLesson? {
        // Reserve the scarcer silhouettes first. Never repeat a target within a run.
        let shapes = deck.birds.filter { $0.photos.contains { ($0.silhouette?.count ?? 0) >= 6 } }
        let final = Array(shapes.shuffled().prefix(3))
        let reserved = Set(final.map { FieldGuide.taxon($0.id) })
        let marked = deck.birds.filter { !reserved.contains(FieldGuide.taxon($0.id)) &&
            $0.photos.contains { $0.primaryMark != nil } }
        guard marked.count >= 6, final.count == 3 else { return nil }
        let targets = Array(marked.shuffled().prefix(6)) + final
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
    func next(visual: PerchProgress, hearing: PerchProgress, now: Date = Date()) -> PerchCatalog.Question? {
        guard !complete else { return nil }
        if !challenges.isEmpty { return challenges[results.count] }
        let byEar = nextIsAudio
        let deck = byEar ? PerchCatalog(birds: sounds.birds.filter { !skipped.contains($0.id) }, groups: sounds.groups) : photos
        let record = byEar ? hearing : visual
        let history = results.filter { $0.heard == byEar }
        let recent = Set(history.suffix(3).map { $0.bird.id })
        let unused = deck.birds.filter { !recent.contains($0.id) }
        let pool = unused.isEmpty ? deck.birds : unused
        let count = record.count
        let due = pool.filter { record.isDue($0.id, now: now, count: count) }
        let newBirds = pool.filter { record.scores[$0.id] == nil }
        let hard = history.suffix(5).filter { $0.hit && !$0.unsure }.count >= 4
        let plumage = !byEar && (hard || results.count % 5 == 3)
        let variants = pool.filter { $0.photos.contains(where: \.challenge) }
        let weak = pool.filter { bird in
            guard let score = record.scores[bird.id] else { return false }
            return score.accuracy < 0.8 || record.reviews?[bird.id]?.level == 1
        }
        func weight(_ bird: PerchCatalog.Bird) -> Double {
            let mistakes = record.confusions?[bird.id]?.values.reduce(0,+) ?? 0
            let misses = 1 - (record.scores[bird.id]?.accuracy ?? 0)
            return misses * 5 + Double(min(5, mistakes)) + Double.random(in: 0..<1)
        }
        let candidates: [PerchCatalog.Bird]
        if !due.isEmpty { candidates = due }
        else if plumage && !variants.isEmpty { candidates = variants }
        else if history.count % 2 == 0 && !weak.isEmpty { candidates = weak }
        else if !newBirds.isEmpty { candidates = newBirds }
        else { candidates = pool }
        let adaptive = regional ? PerchCatalog.regionalPick(pool, progress: record, now: now, clock: count) : nil
        guard let target = adaptive ?? candidates.map({ ($0, weight($0)) }).max(by: { $0.1 < $1.1 })?.0 else { return nil }
        var settings = record
        settings.groups = []
        settings.easy = visual.easy || (!hard && record.confusions?[target.id] == nil && record.mastery(target.id) == .unseen)
        guard let q = deck.question(settings, previous: nil, now: now, target: target, hearing: byEar) else { return nil }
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
    let posts: [PerchCatalog.Post]
    let media: [String: String]

    static func bundled() throws -> Self {
        guard let url = Bundle.main.url(forResource: "media-v1", withExtension: "json", subdirectory: "perch") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return Self(version: 1, catalog: try PerchCatalog.load("catalog"), atlas: try PerchAtlas.load(),
                    posts: try PerchCatalog.load("posts"), media: try JSONDecoder().decode([String:String].self, from: Data(contentsOf: url)))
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
              Set(atlas.regions.map(\.id)).count == atlas.regions.count,
              Set(library.posts.map(\.id)).count == library.posts.count else { throw invalid }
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
