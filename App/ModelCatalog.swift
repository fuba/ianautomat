import Foundation

struct APIConnection: Codable {
    let key: String
    var models: [ModelOption]
}

struct ConnectionSelection: Equatable {
    let revision: UUID
    let id: String
    let model: String
}

enum ModelCatalog {
    static func validID(_ value: String) -> Bool {
        value.utf8.count <= 200 && !value.hasPrefix("sk-") &&
            value.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._:-]*/) != nil
    }

    static func validKey(_ value: String) -> Bool {
        (12...512).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) }
    }

    static func parse(_ data: Data, api: Bool) throws -> [ModelOption] {
        guard data.count <= 2_000_000,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = object[api ? "data" : "models"] as? [[String: Any]], entries.count <= 10_000 else {
            throw AppError.badResponse
        }
        var seen = Set<String>()
        var result: [ModelOption] = []
        for entry in entries {
            guard let id = entry[api ? "id" : "slug"] as? String, validID(id),
                  seen.insert(id).inserted else { continue }
            if api {
                guard candidate(id) else { continue }
            } else if entry["visibility"] as? String != "list" {
                continue
            }
            let name = entry["display_name"] as? String ?? id
            let safeName = !name.isEmpty && name.count <= 120 && !name.contains("sk-") &&
                name.unicodeScalars.allSatisfy {
                    CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " _.:+()/-")).contains($0)
                }
            result.append(ModelOption(slug: id, displayName: safeName ? name : id, visibility: "list"))
        }
        if api {
            result.sort { rank($0.slug) == rank($1.slug) ? $0.slug > $1.slug : rank($0.slug) < rank($1.slug) }
        }
        guard !result.isEmpty else { throw AppError.noModels }
        return result
    }

    private static func candidate(_ id: String) -> Bool {
        let excluded = ["audio", "realtime", "transcribe", "tts", "search", "deep-research",
                        "instruct", "codex", "chat-latest", "image", "preview", "computer-use", "pro-"]
        return id.wholeMatch(of: /(gpt-[4-9]|o[1-9])[a-z0-9.-]*/) != nil &&
            !id.hasSuffix("pro") && !excluded.contains(where: id.contains)
    }

    private static func rank(_ id: String) -> Int {
        if id.contains(/-\d{4}-\d\d-\d\d$/) { return 3 }
        if id.hasSuffix("-mini") { return 0 }
        return id.hasSuffix("-nano") ? 2 : 1
    }
}
