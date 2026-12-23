import Foundation

// Run with test-birdbrain-updates.sh. Only temporary caches and fixture responses are used.
@main struct BirdBrainUpdateTests {
    static func main() async throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let pointer = try Data(contentsOf: folder.appendingPathComponent("latest.json"))
        let revision = (try JSONSerialization.jsonObject(with: pointer) as! [String:Any])["sha256"] as! String
        let data = try Data(contentsOf: folder.appendingPathComponent(revision + ".json"))
        let cache = URL(fileURLWithPath: CommandLine.arguments[2])
        let service = BirdBrainUpdates(cache: cache)
        let result = try await service.refresh { name, limit in
            if name == "latest.json" { return pointer }
            precondition(name == revision + ".json" && limit == data.count)
            return data
        }
        guard let fresh = result else { fatalError("Initial update skipped") }
        let unchanged = try await service.refresh { name, _ in
            precondition(name == "latest.json")
            return pointer
        }
        precondition(unchanged == nil)
        let first = try Data(contentsOf: cache)
        for fault in 0...4 {
            let badHash = String(repeating: "a", count: 64)
            do {
                _ = try await service.refresh { name, _ in
                    if name == "latest.json" {
                        if fault == 0 { throw URLError(.notConnectedToInternet) }
                        if fault == 1 { return Data("unavailable".utf8) }
                        let hash = fault == 4 ? BirdBrainLibrary.digest(Data("{}".utf8)) : badHash
                        return try JSONSerialization.data(withJSONObject:["sha256":hash,"size":fault == 4 ? 2 : data.count])
                    }
                    if fault == 2 { return Data(data.prefix(512)) }
                    if fault == 3 { return data }
                    return Data("{}".utf8)
                }
                fatalError("Accepted broken revision")
            } catch {}
            let after = try Data(contentsOf: cache)
            precondition(first == after)
        }
        let offline = try await BirdBrainUpdates(cache: cache).local()
        precondition(offline.catalog.birds.count == fresh.catalog.birds.count)
        precondition(offline.media == fresh.media && !offline.media.isEmpty)
        let annotated = offline.catalog.birds.flatMap(\.photos).filter { $0.primaryMark != nil }
        precondition(!annotated.isEmpty)
        print("Verified initial sync, unchanged revision, offline restore and failed downloads for", fresh.catalog.birds.count, "species and", annotated.count, "annotated photos")
    }
}
