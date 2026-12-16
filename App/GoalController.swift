import Foundation
import UIKit

@MainActor @Observable
final class GoalController {
    var draft = UserDefaults.standard.string(forKey: "goalDraft") ?? "" {
        didSet { UserDefaults.standard.set(draft, forKey: "goalDraft") }
    }
    var stepLimit = UserDefaults.standard.object(forKey: "stepLimit") as? Int ?? 100 {
        didSet { UserDefaults.standard.set(stepLimit, forKey: "stepLimit") }
    }
    private(set) var current: GoalRun?
    private(set) var history: [GoalRun] = []
    private(set) var error: String?
    private(set) var screenshot: GoalScreenshot?
    private(set) var importingImage = false
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var budget = 0
    private let workspace: Workspace

    init(workspace: Workspace = .local) { self.workspace = workspace }

    var active: Bool { current?.phase.active ?? false }
    var canStart: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.utf8.count <= 16_000 }

    func load() {
        do {
            history = try workspace.load().map { value in
                var run = value
                if run.phase == .running {
                    run.phase = .paused
                    run.logs.append(String(localized: "Execution was interrupted."))
                }
                return run
            }
            if current == nil { current = history.first }
            if let run = current, run.phase.active { draft = run.goal; screenshot = run.screenshot }
        } catch {
            self.error = AppError.storage.localizedDescription
        }
    }

    func start(account: Account) {
        guard !active, !importingImage, canStart, account.connected, !account.selectedModel.isEmpty else { return }
        current = GoalRun(goal: draft.trimmingCharacters(in: .whitespacesAndNewlines), screenshot: screenshot,
                          shortcuts: Automation.names(UserDefaults.standard.string(forKey: "shortcutNames") ?? ""))
        budget = min(100, max(1, stepLimit))
        begin(account: account)
    }

    func pause() {
        guard var run = current, run.phase == .running else { return }
        cancel()
        run.phase = .paused
        run.logs.append(String(localized: "Paused"))
        persist(run)
    }

    func stop() {
        guard var run = current, run.phase.active else { return }
        cancel()
        run.pending = nil
        run.phase = .stopped
        run.logs.append(String(localized: "Stopped"))
        persist(run)
    }

    func launch() async {
        guard var run = current, run.phase == .approval, let operation = run.pending else { return }
        do {
            let url = try run.beginAutomation()
            guard persist(run) else { return }
            let opened = await UIApplication.shared.open(url)
            guard current?.pending?.nonce == operation.nonce, current?.phase == .external else { return }
            if opened && operation.kind == .run_shortcut { return }
            run.pending = nil
            run.phase = opened ? .completed : .blocked
            run.logs.append(opened ? String(localized: "Opened") : String(localized: "Could not open app."))
            persist(run)
        } catch { self.error = displayError(error) }
    }

    func callback(_ url: URL, account: Account) {
        if current == nil { load() }
        guard var run = current, run.acceptCallback(url), persist(run) else { return }
        if run.phase == .paused && budget > 0 && !account.busy && !account.models.isEmpty {
            resume(account: account)
        }
    }

    func resume(account: Account) {
        guard current?.phase.resumable == true, account.connected, !account.selectedModel.isEmpty else { return }
        if budget <= 0 { budget = min(100, max(1, stepLimit)) }
        begin(account: account)
    }

    func update(_ artifact: Artifact, in runID: UUID) {
        guard var run = history.first(where: { $0.id == runID }) ?? (current?.id == runID ? current : nil),
              let index = run.artifacts.firstIndex(where: { $0.id == artifact.id }) else { return }
        run.artifacts[index] = artifact
        persist(run)
    }

    var canEditImage: Bool { !importingImage && (!active || current?.phase == .waiting) }

    func attachImage(_ read: () async throws -> GoalScreenshot) async {
        guard canEditImage else { return }
        let id = generation
        importingImage = true
        defer { importingImage = false }
        do {
            let image = try await read()
            guard generation == id else { return }
            setImage(image)
        } catch {
            if generation == id { self.error = AppError.invalidImage.localizedDescription }
        }
    }

    func removeImage() {
        guard canEditImage else { return }
        setImage(nil)
    }

    private func setImage(_ image: GoalScreenshot?) {
        if var run = current, run.phase == .waiting {
            run.screenshot = image
            run.imageRequested = false
            guard persist(run) else { return }
        }
        screenshot = image
        error = nil
    }

    func answer(_ text: String, account: Account) {
        guard !importingImage, var run = current else { return }
        do {
            try run.answer(text)
            if persist(run) { resume(account: account) }
        } catch { self.error = displayError(error) }
    }

    private func begin(account: Account) {
        guard var run = current else { return }
        error = nil
        cancel()
        run.phase = .running
        run.logs.append(String(localized: "Running"))
        guard persist(run) else { return }
        let id = generation
        do {
            let selection = try account.selection()
            task = Task { [weak self] in
                await self?.execute(account: account, selection: selection, id: id)
            }
        } catch {
            run.phase = .paused
            run.logs.append(displayError(error))
            persist(run)
        }
    }

    private func execute(account: Account, selection: ConnectionSelection, id: UUID) async {
        var failures = 0
        while !Task.isCancelled, generation == id, var run = current {
            guard budget > 0 else {
                run.phase = .limited
                run.logs.append(String(localized: "Step limit reached"))
                persist(run)
                return
            }
            budget -= 1
            run.steps += 1
            guard persist(run) else { return }
            do {
                let token = try await account.token(for: selection)
                try Task.checkCancellation()
                let language = Bundle.main.preferredLocalizations.first == "ja" ? "Japanese" : "English"
                let result = try await OpenAI.next(run: run, model: selection.model, token: token, language: language)
                guard generation == id, !Task.isCancelled, let latest = current else { return }
                try account.require(selection)
                run = latest
                run.tokens += result.tokens ?? 0
                let action = try GoalAction.parse(result.text)
                try run.apply(action)
                failures = 0
                guard persist(run), run.phase == .running else { return }
            } catch {
                guard generation == id, !Task.isCancelled else { return }
                if let latest = current {
                    run.artifacts = latest.artifacts
                    run.logs = latest.logs
                }
                let responseFailure = error as? ResponseFailure
                let retryAfter = responseFailure?.retryAfter ?? (error as? RetryAfter)?.seconds
                let networkError = (error as? URLError).map {
                    [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost].contains($0.code)
                } ?? false
                let retryable = networkError || (error as? AppError)?.retryable == true ||
                    (responseFailure?.retryable ?? (retryAfter.map { $0 <= 86_400 } ?? false))
                run.logs.append(displayError(error))
                if failures < 2, budget > 0, retryable {
                    let base = pow(2, Double(failures + 1))
                    let delay = retryAfter ?? base + Double.random(in: 0...0.5)
                    failures += 1
                    run.logs.append(String(localized: "Retrying…"))
                    guard persist(run) else { return }
                    do { try await Task.sleep(for: .seconds(delay)) }
                    catch { return }
                } else {
                    run.phase = .paused
                    persist(run)
                    return
                }
            }
        }
    }

    @discardableResult
    private func persist(_ run: GoalRun) -> Bool {
        do {
            try workspace.save(run)
            if current?.id == run.id {
                current = run
                if !run.phase.active { screenshot = nil }
            }
            if let index = history.firstIndex(where: { $0.id == run.id }) { history[index] = run }
            else { history.insert(run, at: 0) }
            return true
        } catch {
            self.error = AppError.storage.localizedDescription
            if current?.id == run.id {
                var paused = run
                if paused.phase == .running { paused.phase = .paused }
                current = paused
            }
            return false
        }
    }

    private func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
    }
}
