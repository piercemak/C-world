import Foundation

nonisolated struct PerchCatalog: Decodable {
    struct Bird: Decodable, Identifiable {
        struct Photo: Decodable {
            let file, photographer: String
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
                  anticipatingAnswer: Bool = false, regional: Bool = false) -> Question? {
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
        let beginner = regional && progress.scores[bird.id] == nil &&
            pool.filter { progress.unlocked($0.id) }.count * 4 < pool.count
        let targeted = !beginner && (mode != .practice || !progress.easy || !due.isEmpty || retry != nil)
        func rank(_ other: Bird) -> Int {
            if mode == .lookalikes && other.id == pair { return 5 }
            if mistakes[other.id] != nil { return 4 }
            if pair == other.id { return 3 }
            if bird.groupId == other.groupId { return 2 }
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
        if photos.first?.detailOnly == true,
           let index = photos.firstIndex(where: { $0.detailOnly != true }) {
            photos.swapAt(0, index)
        }
        return Question(bird: bird, options: ([bird] + options).shuffled(),
                        photos: Array(photos.prefix(max(1, progress.imageCount))),
                        review: retry != nil || progress.isDue(bird.id, now: now, count: clock))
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
        let review: Review
        if !hit || unsure || previous?.level == 0 {
            let gap = hit ? 6 : 3
            review = Review(level: hit ? 1 : 0, last: count, file: file,
                            due: now.addingTimeInterval(hit ? 1800 : 600), after: count + gap)
        } else if let old = previous, !isDue(id, now: now, count: count - 1) {
            // Voluntary early repeats should never advance a spaced interval.
            review = Review(level: old.level, last: count, file: file, due: old.due, after: old.after)
        } else {
            let days = [1, 3, 7, 14, 30]
            let level = min(days.count + 1, max(2, (previous?.level ?? 1) + 1))
            let date = Calendar.current.date(byAdding: .day, value: days[level - 2], to: now)!
            review = Review(level: level, last: count, file: file, due: date, after: nil)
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

    struct Mark {
        let feature: String
        let x, y, diameter: CGFloat
        let note: String
        init(_ feature: String, _ x: CGFloat, _ y: CGFloat, _ diameter: CGFloat, _ note: String) {
            self.feature = feature
            self.x = x / 100
            self.y = y / 100
            self.diameter = diameter / 100
            self.note = note
        }
    }
    // A nil mark means the angle obscures the diagnostic detail. Never draw
    // an inferred ring on it. Use an explicitly labelled reference instead.
    static let marks: [String: Mark] = [
        "cade4ee2d688c40125965717517084fd.webp": Mark("Crown", 59, 26, 23, "Compare the crown of the Eurasian Blue Tit with the other bird."),
        "c6a33034b824cff83521daf97b153bee.webp": Mark("Crown", 42, 32, 23, "Compare the crown of the Eurasian Blue Tit with the other bird."),
        "f1085ac0d483f4614638218a7b355f11.webp": Mark("Crown", 59, 20, 23, "Compare the crown of the Eurasian Blue Tit with the other bird."),
        "150d68d722316dbc35a461b76847fd55.webp": Mark("Crown", 55, 18, 23, "Compare the crown of the Great Tit with the other bird."),
        "b39203b6ac665cad093fd249c26ffc99.webp": Mark("Crown", 57, 20, 23, "Compare the crown of the Great Tit with the other bird."),
        "bbca6d64635a24a5586b833c6f37a413.webp": Mark("Crown", 32, 26, 23, "Compare the crown of the Great Tit with the other bird."),
        "c8e952cc5d32debe75957614b95fe1bd.webp": Mark("Neck", 49, 28, 23, "Compare the neck of the Common Wood-Pigeon with the other bird."),
        "848c04384fa7f119c0690c20cb7971cb.webp": Mark("Neck", 44, 32, 23, "Compare the neck of the Common Wood-Pigeon with the other bird."),
        "8d7bbf94e8ac7940ab7f0ec038c2491c.webp": Mark("Neck", 38, 28, 23, "Compare the neck of the Common Wood-Pigeon with the other bird."),
        "c37e6012dce4a1c80315676f079f6e24.webp": Mark("Neck", 40, 24, 23, "Compare the neck of the Stock Dove with the other bird."),
        "60c2782d62e3dee980cdc879370a8e0d.webp": Mark("Neck", 49, 40, 23, "Compare the neck of the Stock Dove with the other bird."),
        "8176c4549b836975996e85f6e995c067.webp": Mark("Neck", 64, 46, 23, "Compare the neck of the Stock Dove with the other bird."),
        "cbf9824059c91b7edbdbf066c4a73cb5.webp": Mark("Shield", 47, 22, 23, "Compare the shield of the Eurasian Coot with the other bird."),
        "12a9abb8a42703c540acb10c9c0fafad.webp": Mark("Shield", 60, 32, 23, "Compare the shield of the Eurasian Coot with the other bird."),
        "e976a4cf9c504fa958145e349a811f54.webp": Mark("Shield", 34, 31, 23, "Compare the shield of the Eurasian Coot with the other bird."),
        "fecd57e62d1e4dae689cd5898c142e08.webp": Mark("Shield", 70, 25, 23, "Compare the shield of the Eurasian Moorhen with the other bird."),
        "1109cbc907235ea6743b44dd75b4b9a5.webp": Mark("Shield", 60, 44, 23, "Compare the shield of the Eurasian Moorhen with the other bird."),
        "599167b38303f7e715734d1122e1c2b6.webp": Mark("Shield", 39, 48, 23, "Compare the shield of the Eurasian Moorhen with the other bird."),
        "2f40abbc9579dda5eb88375e32f454f1.webp": Mark("Crown", 55, 33, 23, "Compare the crown of the Goldcrest with the other bird."),
        "9de63579f4d61f28c39a703b805b812c.webp": Mark("Crown", 51, 23, 23, "Compare the crown of the Goldcrest with the other bird."),
        "e61dbe58549cd5c908dd7b2e7df6fd3f.webp": Mark("Crown", 42, 20, 23, "Compare the crown of the Goldcrest with the other bird."),
        "209db534df53a0d6c63e4f430544d33c.webp": Mark("Crown", 51, 29, 23, "Compare the crown of the Common Firecrest with the other bird."),
        "3642defcd578fff79a38c86189bcfab9.webp": Mark("Crown", 48, 36, 23, "Compare the crown of the Common Firecrest with the other bird."),
        "08f8b17c2d95ea6e28fc75605d1fb42a.webp": Mark("Crown", 55, 34, 23, "Compare the crown of the Common Firecrest with the other bird."),
        "aa41a6a5b291acafd29ed965803afc95.webp": Mark("Nape", 53, 19, 23, "Compare the nape of the Carrion Crow with the other bird."),
        "5398b662504e9832ae9170e0b916f20d.webp": Mark("Nape", 37, 26, 23, "Compare the nape of the Carrion Crow with the other bird."),
        "383ed478e07df25f30c10c6fed6412b2.webp": Mark("Nape", 59, 40, 23, "Compare the nape of the Carrion Crow with the other bird."),
        "189f885622c49414e14c628613330bf0.webp": Mark("Nape", 50, 31, 23, "Compare the nape of the Eurasian Jackdaw with the other bird."),
        "1f2d2b30d1b149e119d36f1e75e094e7.webp": Mark("Nape", 60, 31, 23, "Compare the nape of the Eurasian Jackdaw with the other bird."),
        "e8c3881f812e1e46838a11bf41dc6dad.webp": Mark("Nape", 52, 28, 23, "Compare the nape of the Eurasian Jackdaw with the other bird."),
        "7fb4b3c4e1a65bac165f4bc36a7ac405.webp": Mark("Head", 46, 43, 23, "Compare the head of the Eurasian Curlew with the other bird."),
        "e06ec28c2282bc82c34d0cdc974f9097.webp": Mark("Head", 63, 36, 23, "Compare the head of the Eurasian Curlew with the other bird."),
        "77082275038566810f77ad6c60a02b21.webp": Mark("Head", 23, 46, 23, "Compare the head of the Eurasian Curlew with the other bird."),
        "5c99be57a97d603ea70cc5b77726800c.webp": Mark("Head", 47, 32, 23, "Compare the head of the Eurasian Whimbrel with the other bird."),
        "917db144e0896fe2642e29aff6fa3558.webp": Mark("Head", 57, 29, 23, "Compare the head of the Eurasian Whimbrel with the other bird."),
        "53b50fe96afac8200f58e8a291755051.webp": Mark("Head", 57, 40, 23, "Compare the head of the Eurasian Whimbrel with the other bird."),
        "624818b4cc124301a227149e273cfa24.webp": Mark("Bill", 40, 60, 17, "Trace the yellow bill out to the left of the head."),
        "22c659a9d87f42ec820f3ab7fd16c0d6.webp": Mark("Bill", 27, 40, 19, "The long downward-pointing bill is yellow along its length."),
        "41a0e18195714668bf9b811a5a351d8b.webp": Mark("Legs", 55, 44, 14, "The legs are dark. Snowy can have dark legs too, so check the feet or bill."),
        "d97506183e994037a0149a4cd7793a71.webp": Mark("Bill", 33, 27, 15, "The yellow spear at the front of the head stands out in flight."),
        "a11c96d0a4d24ef394a38a9c9db5c9f6.webp": Mark("Bill", 60, 40, 13, "Look for the sliver of yellow projecting from the head."),
        "8c9dde11b1744ac3b0703e2fd13be7c4.webp": Mark("Bill", 32, 29, 17, "Follow the feeding bird’s dark bill all the way to its tip."),
        "b6800fc05c30460596f03069545f955c.webp": Mark("Bill", 51, 33, 11, "The angled bill looks black beyond the base."),
        "9c78a5dbfba24cda9c339ac43a0169ec.webp": Mark("Bill", 55, 30, 10, "Even at a distance the bill makes a dark line."),
        "8f802e7ebbb24c3f8b2b2083d7af484b.webp": Mark("Bill", 60, 30, 11, "The bent neck leads to a narrow dark bill."),
        "855758a1c5644b3881156a7338a8e980.webp": Mark("Legs", 23, 85, 12, "Look at the bright yellow toes trailing behind the dark legs."),
        "5e4d41c8789e4b4cb9e4f1cfd839d32c.webp": Mark("Wing", 43, 52, 22, "Separate dark spots break up the brown wing."),
        "6587d3b0314845e9b415409dfc71b326.webp": Mark("Neck", 30, 33, 15, "The dark dot sits just below the cheek. It doesn’t wrap around the neck."),
        "bbafb733abcb4b478a517ba51569f4ce.webp": Mark("Wing", 43, 51, 18, "Notice the black dots along the folded wing."),
        "f521a55985b6445da4e39a50eec6b36a.webp": Mark("Wing", 55, 54, 14, "Look for separate black spots on the wing coverts."),
        "055f9618a7f6482cb470af43987ee250.webp": Mark("Neck", 39, 30, 12, "The black crescent curves across the nape."),
        "58cf8f8a74e447dfabcb510eb86cc308.webp": Mark("Neck", 43, 25, 11, "Follow the dark half-collar behind the head."),
        "988bf58d157c4aaa81d17096615cb9d7.webp": Mark("Neck", 32, 42, 12, "The black mark runs around the back of the neck."),
        "fff0b2c35ab34c64b160a77398fe5a46.webp": Mark("Wing", 46, 60, 16, "This smooth patch lacks the bold black spots of Mourning Dove."),
        "b426a631dbfb445eb6c92cc62bf8c3af.webp": Mark("Neck", 28, 24, 13, "From this angle only a short stretch of the collar shows."),
        "e330f02170ae43b485c575569f681ce6.webp": Mark("Breast", 52, 60, 21, "The warm rust color extends well up the breast."),
        "371ea326e2984d27862c943a7a7e5a65.webp": Mark("Face", 58, 33, 16, "A pale eyebrow separates the dark cap from the stripe through the eye."),
        "49fc4f51676346929d17964681c88a6d.webp": Mark("Breast", 67, 52, 18, "Look at the orange wash below the throat."),
        "ddf18cd3448e4551a23421cb6b6f616a.webp": Mark("Face", 56, 36, 20, "Follow the dark stripe back from the eye beneath a white brow."),
        "2a7b834223a24058bf3c996449e10848.webp": Mark("Breast", 54, 50, 20, "The breast is warm buff rather than white."),
        "230693f5d7004c5da36ca54597aabac6.webp": Mark("Face", 60, 46, 15, "The eye sits in a white cheek without a broad dark stripe."),
        "c2acb46570604503aa0108de815f6e98.webp": Mark("Breast", 45, 67, 17, "Follow the white throat down onto the pale breast."),
        "7be4613f106f457a93a1c7d9026f88a9.webp": Mark("Face", 32, 56, 15, "Look for the clean white area around the eye."),
        "6bba2cc87a114fa8a039dff1a5ff29bf.webp": Mark("Breast", 39, 57, 13, "White extends down the chest. Check here instead of near the tail."),
        // Song Sparrow
        "af40b98b3d234d95b40149ba5783ce39.webp": Mark("Breast", 54, 42, 19, "Follow the narrow stripes down from the throat. They separate into streaks across the pale breast."),
        "417d8b4a3c724adcac78820e833316f2.webp": Mark("Breast", 51, 52, 23, "The brown streaks continue down the breast and onto the sides."),
        "82331c40f7324f458b61225b7a77bef5.webp": Mark("Breast", 60, 48, 13, "Even at this distance you can see dark lines across the pale chest."),
        "71c0300303ef4b0f8229e0c857150a5d.webp": Mark("Breast", 64, 53, 20, "The bird is in shadow, but the separate pale and dark lines on its breast are still visible."),
        "07437a163d0f4a5c89ec36d0efa4b3b8.webp": Mark("Breast", 67, 61, 21, "Several bold streaks run down the pale breast. You don’t need to see a central spot."),
        // House Sparrow
        "9c659f0bd6c04ebca09934c59aa09ca6.webp": Mark("Breast", 34, 62, 18, "This female or young bird has a plain breast. The broad band across it is a shadow."),
        "e2e7feb40dcf42e090328c8308e115d5.webp": Mark("Breast", 60, 46, 15, "The male’s dark throat patch sits above a plain gray breast."),
        "feeeefb054c148cf82e45d6bcf74e6ee.webp": Mark("Breast", 42, 56, 17, "Look below the bill. The dull brown underparts lack the bold breast streaks of Song Sparrow."),
        "8209d4ee6b3e45799fa7ce830a797ac9.webp": Mark("Breast", 44, 43, 14, "Below the dark throat, this male’s pale breast is plain."),
        "54302c57f7be44728ef608da1db12a18.webp": Mark("Breast", 40, 33, 17, "The male’s bib is a solid black patch. The breast below it has no vertical streaks."),
        // Purple Finch
        "68e022122ba743ca8e2009e4b2cf547a.webp": Mark("Face", 50, 27, 22, "A pale stripe above the eye contrasts with a darker cheek. Look at the whole face pattern."),
        "15ed70d2e6b54d068c8e40f963f0ad1e.webp": Mark("Color", 38, 33, 30, "The raspberry wash extends from the crown into the nape and upper back."),
        "0b68f64b0e0d434a8368565aea055d8b.webp": Mark("Color", 56, 40, 25, "Red extends past the head across the back and shoulders."),
        "abadc088907e49d48355843107ac6344.webp": Mark("Color", 70, 38, 29, "The rich rose color extends down the nape and across the upper back."),
        // House Finch
        "5d177b40a6704aa59637fa5df35670ac.webp": Mark("Color", 56, 28, 23, "The male’s red face and chest contrast with a browner, streaked back and sides."),
        "d040568106374ce5bf595a138273df11.webp": Mark("Face", 29, 23, 23, "The brown face is relatively uniform. There’s no bold pale stripe above the eye."),
        "daf5740c3f1f433490cbd3070a8d7686.webp": Mark("Color", 53, 56, 19, "Notice the contrast between the red head and breast and the streaked sides."),
        "4028fd77e54a433b91b38579a29aeb85.webp": Mark("Face", 62, 17, 26, "The markings on this brown head are subtle. Compare the area above the eye."),
        "a4181bbc86fa4c27908a0b0408ebf334.webp": Mark("Color", 69, 41, 29, "The red is strongest around the face and chest. Brown streaks are visible along the sides."),
        // Downy Woodpecker
        "8c31d976edc24c91a24b1215d572f662.webp": Mark("Bill", 65, 32, 13, "The bill projects only a short distance compared with the length of the head."),
        "3d4fb84edfa94179a4d786494a8764cb.webp": Mark("Bill", 69, 20, 14, "The pointed bill is small relative to the round head. A side view makes this easier to judge."),
        "60d6b72fc45646bc9afd738409e46cca.webp": Mark("Bill", 16, 44, 19, "Compare the short tip projecting out from the bristles with the much longer head behind it."),
        // Hairy Woodpecker
        "79f85fbda220473cb7dae0a3b5c67d32.webp": Mark("Bill", 69, 26, 18, "Ignore the food at the tip. Look at the sturdy bill projecting from the face."),
        "938a4ba50d624b689956d31d154b52ef.webp": Mark("Bill", 76, 44, 22, "The long, straight bill projects well beyond the feathers at its base."),
        "e9a5fe6e8b7649ff88bf08c3aeac7049.webp": Mark("Bill", 46, 33, 17, "The bill points up the trunk. Compare its length with the head along the same diagonal."),
        "16868442e93d4c4e9e02237c8dffbba9.webp": Mark("Bill", 46, 32, 20, "Look at how far the bill extends toward the branch. It is nearly as long as the head."),
        "12b2ab308ea14240987e4e0fe6e60293.webp": Mark("Bill", 68, 35, 19, "Even upside down, you can compare this long bill with the head behind it."),
        // Cooper's Hawk
        "76649029070c49939fdcd58b660e91d1.webp": Mark("Chest", 51, 42, 20, "Fine brown streaks taper down the pale chest. This is a supporting clue on young birds."),
        "5eedcac51a5b45eaada98ef5b9308ae3.webp": Mark("Head", 60, 15, 25, "The broad crown and projecting head give this young hawk an angular profile."),
        "f63b2acaa1274a3f84b48b307977f1f4.webp": Mark("Chest", 55, 33, 26, "The streaks are narrow against a pale background. A head-on view makes head shape harder to judge."),
        "ebaa57c23381482898aee8ae962ddd54.webp": Mark("Head", 55, 18, 26, "The dark cap and lighter nape make the adult’s head look more angular."),
        "d90a7389ea3d42abb6b32d65335c2c1a.webp": Mark("Chest", 41, 47, 23, "Notice the long, fairly fine dark streaks on the pale underside of this young hawk."),
        // Sharp-shinned Hawk
        "49df0cd659624c19a04c5c45805e9b4a.webp": Mark("Head", 46, 24, 14, "The head looks small and rounded relative to the shoulders. Use this with other clues."),
        "5355a27401c3417d8450696fb6d1a046.webp": Mark("Head", 47, 43, 12, "In flight the small head projects only slightly beyond the leading edge of the wings."),
        "2447c33733c44728b7164d4601b5bbd5.webp": Mark("Head", 46, 32, 19, "The small rounded head sits close to the shoulders in this side view."),
        "78d73f6c46254910a9dc5720d6b5e49b.webp": Mark("Head", 48, 15, 18, "The adult’s small, rounded head blends into the dark nape. Posture can change this impression."),
        "5c331bfaebd342e694ed748198de5aec.webp": Mark("Chest", 61, 44, 24, "The dark markings are broader and more diffuse across the young bird’s warm-toned chest."),
    ]

    struct Comparison {
        let pair: Pair
        let actual, alternative: PerchCatalog.Bird.Photo
        let actualMark, alternativeMark: Mark
    }
    // Alternate angles illustrate a second clue without pretending it is
    // visible on the question photo. Woodpecker wings show a shared trait.
    static let additional: [String: Mark] = [
        "cade4ee2d688c40125965717517084fd.webp": Mark("Breast", 49, 65, 23, "Compare the breast of the Eurasian Blue Tit with the other bird."),
        "c6a33034b824cff83521daf97b153bee.webp": Mark("Breast", 50, 57, 23, "Compare the breast of the Eurasian Blue Tit with the other bird."),
        "f1085ac0d483f4614638218a7b355f11.webp": Mark("Breast", 63, 45, 23, "Compare the breast of the Eurasian Blue Tit with the other bird."),
        "150d68d722316dbc35a461b76847fd55.webp": Mark("Breast", 57, 40, 23, "Compare the breast of the Great Tit with the other bird."),
        "b39203b6ac665cad093fd249c26ffc99.webp": Mark("Breast", 60, 42, 23, "Compare the breast of the Great Tit with the other bird."),
        "bbca6d64635a24a5586b833c6f37a413.webp": Mark("Breast", 44, 53, 23, "Compare the breast of the Great Tit with the other bird."),
        "c8e952cc5d32debe75957614b95fe1bd.webp": Mark("Eye", 57, 20, 23, "Compare the eye of the Common Wood-Pigeon with the other bird."),
        "848c04384fa7f119c0690c20cb7971cb.webp": Mark("Eye", 40, 21, 23, "Compare the eye of the Common Wood-Pigeon with the other bird."),
        "8d7bbf94e8ac7940ab7f0ec038c2491c.webp": Mark("Eye", 47, 21, 23, "Compare the eye of the Common Wood-Pigeon with the other bird."),
        "c37e6012dce4a1c80315676f079f6e24.webp": Mark("Eye", 32, 11, 23, "Compare the eye of the Stock Dove with the other bird."),
        "60c2782d62e3dee980cdc879370a8e0d.webp": Mark("Eye", 45, 30, 23, "Compare the eye of the Stock Dove with the other bird."),
        "8176c4549b836975996e85f6e995c067.webp": Mark("Eye", 70, 33, 23, "Compare the eye of the Stock Dove with the other bird."),
        "cbf9824059c91b7edbdbf066c4a73cb5.webp": Mark("Bill", 48, 33, 23, "Compare the bill of the Eurasian Coot with the other bird."),
        "12a9abb8a42703c540acb10c9c0fafad.webp": Mark("Bill", 68, 51, 23, "Compare the bill of the Eurasian Coot with the other bird."),
        "e976a4cf9c504fa958145e349a811f54.webp": Mark("Bill", 28, 47, 23, "Compare the bill of the Eurasian Coot with the other bird."),
        "fecd57e62d1e4dae689cd5898c142e08.webp": Mark("Bill", 73, 29, 23, "Compare the bill of the Eurasian Moorhen with the other bird."),
        "1109cbc907235ea6743b44dd75b4b9a5.webp": Mark("Bill", 62, 49, 23, "Compare the bill of the Eurasian Moorhen with the other bird."),
        "599167b38303f7e715734d1122e1c2b6.webp": Mark("Bill", 36, 55, 23, "Compare the bill of the Eurasian Moorhen with the other bird."),
        "2f40abbc9579dda5eb88375e32f454f1.webp": Mark("Face", 53, 45, 23, "Compare the face of the Goldcrest with the other bird."),
        "9de63579f4d61f28c39a703b805b812c.webp": Mark("Face", 49, 33, 23, "Compare the face of the Goldcrest with the other bird."),
        "e61dbe58549cd5c908dd7b2e7df6fd3f.webp": Mark("Face", 47, 22, 23, "Compare the face of the Goldcrest with the other bird."),
        "209db534df53a0d6c63e4f430544d33c.webp": Mark("Face", 52, 38, 23, "Compare the face of the Common Firecrest with the other bird."),
        "3642defcd578fff79a38c86189bcfab9.webp": Mark("Face", 47, 44, 23, "Compare the face of the Common Firecrest with the other bird."),
        "08f8b17c2d95ea6e28fc75605d1fb42a.webp": Mark("Face", 54, 42, 23, "Compare the face of the Common Firecrest with the other bird."),
        "aa41a6a5b291acafd29ed965803afc95.webp": Mark("Eye", 61, 14, 23, "Compare the eye of the Carrion Crow with the other bird."),
        "5398b662504e9832ae9170e0b916f20d.webp": Mark("Eye", 44, 22, 23, "Compare the eye of the Carrion Crow with the other bird."),
        "383ed478e07df25f30c10c6fed6412b2.webp": Mark("Eye", 65, 34, 23, "Compare the eye of the Carrion Crow with the other bird."),
        "189f885622c49414e14c628613330bf0.webp": Mark("Eye", 44, 26, 23, "Compare the eye of the Eurasian Jackdaw with the other bird."),
        "1f2d2b30d1b149e119d36f1e75e094e7.webp": Mark("Eye", 67, 26, 23, "Compare the eye of the Eurasian Jackdaw with the other bird."),
        "e8c3881f812e1e46838a11bf41dc6dad.webp": Mark("Eye", 62, 25, 23, "Compare the eye of the Eurasian Jackdaw with the other bird."),
        "7fb4b3c4e1a65bac165f4bc36a7ac405.webp": Mark("Bill", 37, 49, 23, "Compare the bill of the Eurasian Curlew with the other bird."),
        "e06ec28c2282bc82c34d0cdc974f9097.webp": Mark("Bill", 74, 43, 23, "Compare the bill of the Eurasian Curlew with the other bird."),
        "77082275038566810f77ad6c60a02b21.webp": Mark("Bill", 17, 51, 23, "Compare the bill of the Eurasian Curlew with the other bird."),
        "5c99be57a97d603ea70cc5b77726800c.webp": Mark("Bill", 38, 38, 23, "Compare the bill of the Eurasian Whimbrel with the other bird."),
        "917db144e0896fe2642e29aff6fa3558.webp": Mark("Bill", 65, 32, 23, "Compare the bill of the Eurasian Whimbrel with the other bird."),
        "53b50fe96afac8200f58e8a291755051.webp": Mark("Bill", 62, 46, 23, "Compare the bill of the Eurasian Whimbrel with the other bird."),
        "07437a163d0f4a5c89ec36d0efa4b3b8.webp": Mark("Face", 66, 44, 18, "Follow the dark line below the pale cheek. The head has several bold, contrasting stripes."),
        "9c659f0bd6c04ebca09934c59aa09ca6.webp": Mark("Face", 32, 47, 17, "The pale eyebrow is subtle on this female or young bird. Notice how little contrast there is below the cheek."),
        "62889b5ecc9b4e0caea97fed7fb73d0c.webp": Mark("Wings", 68, 51, 16, "White spots stand out against the dark wing. This pattern helps narrow the choices, but both species share it."),
        "16868442e93d4c4e9e02237c8dffbba9.webp": Mark("Wings", 59, 47, 18, "Hairy also has white markings on dark wings. Check the length of the bill before deciding.")
    ]

    static func compare(_ bird: PerchCatalog.Bird, photo: PerchCatalog.Bird.Photo,
                        with choice: PerchCatalog.Bird, feature: String? = nil) -> Comparison? {
        guard let pair = pair(for: bird.id), pair.other(bird.id) == choice.id else { return nil }
        func find(_ image: PerchCatalog.Bird.Photo, _ feature: String?) -> Mark? {
            guard let feature = feature else { return marks[image.file] }
            return [marks[image.file], additional[image.file]].compactMap { $0 }.first { $0.feature == feature }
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
        let names = bird.photos.flatMap { [marks[$0.file]?.feature, additional[$0.file]?.feature] }
        return Set(names.compactMap { $0 }).sorted()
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
    var regional = false
    var results: [Result] = []
    var skipped = Set<String>()
    var complete: Bool { results.count >= length }
    var nextIsAudio: Bool {
        results.count % 3 == 2 && sounds.birds.filter { !skipped.contains($0.id) }.count >= 2
    }
    func next(visual: PerchProgress, hearing: PerchProgress, now: Date = Date()) -> PerchCatalog.Question? {
        guard !complete else { return nil }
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
        settings.easy = !hard && record.confusions?[target.id] == nil && record.mastery(target.id) == .unseen
        guard let q = deck.question(settings, previous: nil, now: now, target: target) else { return nil }
        var images = q.photos
        if plumage, let challenge = target.photos.filter(\.challenge).randomElement() {
            images = [challenge] + images.filter { $0.file != challenge.file }.prefix(images.count - 1)
        }
        let simplify = settings.easy && due.isEmpty && q.options.count == 4
        let options = simplify ? ([target] + q.options.filter { $0.id != target.id }.prefix(2)).shuffled() : q.options
        return .init(bird: target, options: options, photos: images, review: q.review)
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
