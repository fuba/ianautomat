import Foundation
import Testing
@testable import ianautomat

@Test func catalogsAcceptBothConnectionsAndBoundUntrustedLabels() throws {
    let api = Data(#"{"data":[{"id":"gpt-4.1"},{"id":"gpt-4.1-mini"},{"id":"gpt-4.1"},{"id":"gpt-audio"},{"id":"sk-secret"}]}"#.utf8)
    #expect(try ModelCatalog.parse(api, api: true).map(\.slug) == ["gpt-4.1-mini", "gpt-4.1"])
    let plan = Data(#"{"models":[{"slug":"gpt-6.1-sol","display_name":"sk-private","visibility":"list"},{"slug":"hidden","visibility":"hide"}]}"#.utf8)
    #expect(try ModelCatalog.parse(plan, api: false).first?.displayName == "gpt-6.1-sol")
    #expect(!ModelCatalog.validID("sk-secret"))
}

@Test func questionsPauseTheSameRunAndKeepUserReplies() throws {
    var run = GoalRun(goal: "Make a packing list")
    let action = try GoalAction.parse(#"{"action":"ask_user","title":"","message":"How many days?","body":"","items":[],"operation":""}"#)
    try run.apply(action)
    #expect(run.phase == .waiting)
    #expect(run.question == "How many days?")
    try run.answer("Three")
    #expect(run.phase == .paused)
    #expect(run.dialogue?.last?.answer == "Three")
    #expect(run.question == nil)
    #expect(run.transcript.contains("Three"))
}

@Test func oldRunsDecodeAndNewQuestionStateSurvivesSaving() throws {
    let legacy = #"{"id":"503C1307-077A-4BCC-90DF-BB2463B491E0","date":0,"goal":"Old goal","phase":"paused","steps":1,"tokens":0,"artifacts":[],"logs":[]}"#
    let run = try JSONDecoder().decode(GoalRun.self, from: Data(legacy.utf8))
    #expect(run.dialogue == nil)
    #expect(run.screenshot == nil)
    #expect(try JSONDecoder().decode(GoalRun.self, from: JSONEncoder().encode(run)) == run)
}

@Test func htmlDocumentsBlockActiveContentAndExternalResources() throws {
    let html = "<style>p{font-size:22px}</style><p>Local result</p>"
    #expect(try HTMLDocument.validate(html) == html)
    #expect(HTMLDocument.wrap(html).contains("default-src 'none'"))
    for unsafe in ["<script>alert(1)</script>", "<p onclick='x()'>Hi</p>", "<img src='https://example.com'>",
                   "<iframe srcdoc='x'></iframe>", "<a href='javascript:alert(1)'>Hi</a>", "<meta http-equiv='refresh'>"] {
        #expect(throws: AppError.self) { try HTMLDocument.validate(unsafe) }
    }
}

@Test func visionStartsWithRecognizedTextAndCanRequestTheImage() throws {
    var run = GoalRun(goal: "Summarize")
    run.screenshot = GoalScreenshot(jpeg: Data([1, 2, 3]), text: "One two three four five six seven eight nine ten", width: 10, height: 20)
    #expect(!run.needsImage)
    try run.apply(GoalAction.parse(#"{"action":"inspect_screen","title":"","message":"","body":"","items":[],"operation":""}"#))
    #expect(run.needsImage)
    #expect(throws: AppError.self) {
        try run.apply(GoalAction.parse(#"{"action":"inspect_screen","title":"","message":"","body":"","items":[],"operation":""}"#))
    }
}

@MainActor @Test func plannersRejectChangesToConnectionOrModel() throws {
    let store = AccountStore(service: "dev.fuba.ianautomat.test." + UUID().uuidString)
    defer { store.delete() }
    try store.save(SavedAccounts(active: "api-key", api: APIConnection(key: "test-key-value", models: [
        ModelOption(slug: "gpt-4.1", displayName: "gpt-4.1", visibility: "list")
    ])))
    let account = Account(store: store)
    account.load()
    let selection = try account.selection()
    account.selectedModel = "gpt-4.1-mini"
    #expect(throws: AppError.connectionChanged) { try account.require(selection) }
}

@MainActor @Test func failedAPIConfigurationPreservesTheWorkingConnection() async throws {
    let store = AccountStore(service: "dev.fuba.ianautomat.test." + UUID().uuidString)
    defer { store.delete() }
    let account = Account(store: store)
    await account.configureAPI(key: "test-key-value", model: "gpt-4.1")
    let before = try account.selection()
    await account.configureAPI(key: "", model: "gpt-4.1")
    #expect(try account.selection() == before)
    #expect(try store.load().api?.key == "test-key-value")
    account.chooseAPIModel("gpt-4.1-mini")
    #expect(account.models.contains { $0.slug == "gpt-4.1-mini" })
    #expect(throws: AppError.connectionChanged) { try account.require(before) }
    account.forgetAPI()
    #expect(try store.load().api == nil)
    #expect(!account.connected)
}

@Test func savedQuestionsAndImagesRoundTrip() throws {
    let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: path) }
    let workspace = Workspace(directory: path)
    var run = GoalRun(goal: "Read the picture")
    run.screenshot = GoalScreenshot(jpeg: Data([1, 2]), text: "Text", width: 10, height: 20)
    try run.apply(GoalAction.parse(#"{"action":"ask_user","title":"","message":"Which part?","body":"","items":[],"operation":""}"#))
    try workspace.save(run)
    #expect(try workspace.load() == [run])
    try run.answer("The heading")
    #expect(run.phase.resumable)
    #expect(run.phase.active)
}

import UIKit

@MainActor @Test func screenshotIsResizedAndRecognizedOnDevice() async throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 400), format: format)
    let data = renderer.pngData { context in
        UIColor.white.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 2000, height: 400))
        NSString(string: "Weekend checklist and notifications").draw(at: CGPoint(x: 40, y: 100),
            withAttributes: [.font: UIFont.systemFont(ofSize: 88), .foregroundColor: UIColor.black])
    }
    let image = try await GoalScreenshot.read(data)
    #expect(image.width == 1600)
    #expect(image.text.lowercased().contains("weekend"))
    #expect(!image.needsImage)
    #expect(UIImage(data: image.jpeg) != nil)
}

@Test func requestOnlyOffersInspectionWhenUseful() throws {
    var run = GoalRun(goal: "Read notifications")
    func body() throws -> String {
        let request = try OpenAI.goalRequest(run: run, model: "gpt-4.1", token: "test-secret", language: "Japanese")
        let data = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["store"] as? Bool == false)
        #expect(json["stream"] as? Bool == true)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("test-secret"))
        return text
    }
    #expect(try !body().contains("input_image"))
    run.screenshot = GoalScreenshot(jpeg: Data([1, 2, 3]), text: "The meeting will take place tomorrow morning.", width: 20, height: 10)
    let initial = try body()
    #expect(initial.contains("tomorrow"))
    #expect(!initial.contains("input_image"))
    run.imageRequested = true
    #expect(try body().contains("input_image"))
}

@MainActor @Test func waitingGoalCanReplaceAnImageWithoutReusingItAfterStop() async throws {
    let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: path) }
    let workspace = Workspace(directory: path)
    let run = GoalRun(goal: "Read this", phase: .waiting, question: "Which message?", imageRequested: true)
    try workspace.save(run)
    let controller = GoalController(workspace: workspace)
    controller.load()
    let image = GoalScreenshot(jpeg: Data([1, 2]), text: "Notification", width: 10, height: 20)
    await controller.attachImage { image }
    #expect(try workspace.load().first?.screenshot == image)
    #expect(controller.current?.imageRequested == false)
    controller.removeImage()
    #expect(try workspace.load().first?.screenshot == nil)
    await controller.attachImage {
        controller.stop()
        return image
    }
    #expect(controller.screenshot == nil)
    #expect(controller.current?.phase == .stopped)
}

@Test func quotaErrorsDoNotRetry() {
    let failure = ResponseFailure(status: 429, requestID: nil, fields: ["code": "insufficient_quota"])
    #expect(!failure.retryable)
}
