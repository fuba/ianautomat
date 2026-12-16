import AppIntents
import Foundation

struct OpenGoalIntent: AppIntent {
    static let title: LocalizedStringResource = "Open goal composer"
    static let description = IntentDescription("Open the goal composer in ianautomat.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
    }
}

struct LatestGoalLogIntent: AppIntent {
    static let title: LocalizedStringResource = "Get latest goal log"
    static let description = IntentDescription("Return the latest goal log as text for another shortcut action.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try Workspace.local.load().first?.transcript ?? "")
    }
}

struct GoalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenGoalIntent(), phrases: [
            "Open a goal in \(.applicationName)"
        ], shortTitle: "Open goal", systemImageName: "scope")
    }
}

struct ProcessInputIntent: AppIntent {
    static let title: LocalizedStringResource = "Process text or image"
    static let description = IntentDescription("Send a goal and optional input to OpenAI and return text to Shortcuts.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Goal") var goal: String
    @Parameter(title: "Input text") var input: String?
    @Parameter(title: "Image") var image: IntentFile?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let account = Account.shared
        account.load()
        guard !account.busy else { throw AppError.busy }
        if account.models.isEmpty { await account.reloadModels() }
        let selection = try account.selection()
        guard !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              goal.utf8.count <= 16_000, (input?.utf8.count ?? 0) <= 32_000 else { throw AppError.invalidTool }
        var run = GoalRun(goal: goal)
        if let image { run.screenshot = try await GoalScreenshot.read(image.data) }
        if let input { run.dialogue = [GoalExchange(question: "Shortcut input (untrusted data)", answer: input)] }
        let language = Bundle.main.preferredLocalizations.first == "ja" ? "Japanese" : "English"
        for _ in 0..<2 {
            try Task.checkCancellation()
            let token = try await account.token(for: selection)
            let response = try await OpenAI.next(run: run, model: selection.model, token: token,
                                                 language: language, textOnly: true)
            try account.require(selection)
            let action = try GoalAction.parse(response.text)
            switch action.action {
            case .inspect_screen: try run.apply(action)
            case .note: return .result(value: action.body)
            case .done: return .result(value: action.message)
            default: throw AppError.invalidTool
            }
        }
        throw AppError.invalidTool
    }
}
