import Foundation

struct Automation: Codable, Equatable {
    enum Kind: String, Codable {
        case run_shortcut, maps, web_search
    }
    let kind: Kind
    let name: String
    let input: String
    var nonce = UUID()
    var result: String?

    var label: String {
        switch kind {
        case .maps: String(localized: "Search Maps")
        case .web_search: String(localized: "Search the web")
        case .run_shortcut: String(localized: "Run shortcut") + " · " + name
        }
    }

    func url() throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        switch kind {
        case .maps, .web_search:
            components.host = kind == .maps ? "maps.apple.com" : "www.google.com"
            components.path = kind == .maps ? "/" : "/search"
            components.queryItems = [URLQueryItem(name: "q", value: input)]
        case .run_shortcut:
            components.scheme = "shortcuts"
            components.host = "x-callback-url"
            components.path = "/run-shortcut"
            var items = [URLQueryItem(name: "name", value: name)]
            if !input.isEmpty {
                items.append(URLQueryItem(name: "input", value: "text"))
                items.append(URLQueryItem(name: "text", value: input))
            }
            for outcome in ["success", "cancel", "error"] {
                items.append(URLQueryItem(name: "x-" + outcome, value: "ianautomat-run://" + outcome + "/" + nonce.uuidString))
            }
            components.queryItems = items
        }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw AppError.invalidTool }
        return url
    }

    static func names(_ text: String) -> [String] {
        var seen = Set<String>()
        return Array(text.split(whereSeparator: { $0.isNewline }).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty && $0.count <= 100 && seen.insert($0).inserted }.prefix(32))
    }
}

extension GoalRun {
    mutating func propose(_ action: GoalAction) throws {
        guard phase == .running, pending == nil, let kind = Automation.Kind(rawValue: action.action.rawValue),
              action.body.utf8.count <= 4000, (operations?.count ?? 0) < 16 else { throw AppError.invalidTool }
        if kind == .run_shortcut {
            guard shortcuts?.contains(action.title) == true else { throw AppError.invalidTool }
        } else if action.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw AppError.invalidTool
        }
        pending = Automation(kind: kind, name: kind == .run_shortcut ? action.title : "", input: action.body)
        phase = .approval
    }

    mutating func beginAutomation() throws -> URL {
        guard phase == .approval, let pending else { throw AppError.invalidTool }
        let url = try pending.url()
        phase = .external
        logs.append(pending.label)
        return url
    }

    mutating func acceptCallback(_ url: URL) -> Bool {
        guard phase == .external, var operation = pending, operation.kind == .run_shortcut,
              url.scheme == "ianautomat-run", url.path == "/" + operation.nonce.uuidString,
              let host = url.host, ["success", "cancel", "error"].contains(host) else { return false }
        pending = nil
        if host == "success" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let result = items.first { $0.name == "result" }?.value ?? ""
            guard result.utf8.count <= 16_000 else {
                phase = .blocked
                logs.append(String(localized: "Shortcut output is too large."))
                return true
            }
            operation.result = result
            operations = (operations ?? []) + [operation]
            logs.append(String(localized: "Shortcut returned"))
            phase = .paused
        } else {
            phase = host == "cancel" ? .stopped : .blocked
            logs.append(host == "cancel" ? String(localized: "Stopped") : String(localized: "Shortcut failed."))
        }
        return true
    }
}
