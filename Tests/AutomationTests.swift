import Foundation
import Testing
@testable import ianautomat

@Test func shortcutRoundTripBindsNameInputAndSingleCallback() throws {
    var run = GoalRun(goal: "Run a shortcut", shortcuts: ["記録 & 集計"])
    let action = try GoalAction.parse(#"{"action":"run_shortcut","title":"記録 & 集計","body":"a+b & #1","message":"","items":[],"operation":""}"#)
    try run.apply(action)
    #expect(run.phase == .approval)
    let url = try run.beginAutomation()
    let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(url.scheme == "shortcuts")
    #expect(query.first { $0.name == "text" }?.value == "a+b & #1")
    #expect(query.first { $0.name == "name" }?.value == action.title)
    let success = try #require(query.first { $0.name == "x-success" }?.value)
    let rejectedWrongNonce = (!run.acceptCallback(URL(string: "ianautomat-run://success/wrong?result=x")!))
    #expect(rejectedWrongNonce)
    let reply = try #require(URL(string: success + "?result=42"))
    let acceptedReply = (run.acceptCallback(reply))
    #expect(acceptedReply)
    let rejectedReplay = (!run.acceptCallback(reply))
    #expect(rejectedReplay)
    #expect(run.phase == .paused)
    #expect(run.operations?.last?.result == "42")
    let request = try OpenAI.goalRequest(run: run, model: "test", token: "test", language: "Japanese")
    #expect(String(decoding: try #require(request.httpBody), as: UTF8.self).contains("42"))
}

@Test func unregisteredShortcutsAndArbitraryURLsCannotRun() throws {
    var run = GoalRun(goal: "Test")
    let action = try GoalAction.parse(#"{"action":"run_shortcut","title":"Other","body":"","message":"","items":[],"operation":""}"#)
    #expect(throws: AppError.self) { try run.apply(action) }
    #expect(run.pending == nil)
    let maps = try GoalAction.parse(#"{"action":"maps","title":"","body":"https://example.org/&q=other","message":"","items":[],"operation":""}"#)
    try run.apply(maps)
    let url = try run.beginAutomation()
    #expect(url.host == "maps.apple.com")
    #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.count == 1)
    #expect(throws: AppError.self) { try run.beginAutomation() }
}

@Test func cancelledShortcutSurvivesRelaunchAndCannotRepeat() throws {
    var run = GoalRun(goal: "Run", shortcuts: ["Example"])
    try run.apply(GoalAction.parse(#"{"action":"run_shortcut","title":"Example","body":"","message":"","items":[],"operation":""}"#))
    let url = try run.beginAutomation()
    let callback = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "x-cancel" }?.value)
    var restored = try JSONDecoder().decode(GoalRun.self, from: JSONEncoder().encode(run))
    let acceptedCancellation = (restored.acceptCallback(URL(string: callback)!))
    #expect(acceptedCancellation)
    #expect(restored.phase == .stopped)
    #expect(restored.pending == nil)
}

@Test func shortcutIntentDoesNotOfferDeviceActions() throws {
    let run = GoalRun(goal: "Summarize", shortcuts: ["Example"])
    for textOnly in [false, true] {
        let request = try OpenAI.goalRequest(run: run, model: "test", token: "test", language: "Japanese", textOnly: textOnly)
        let data = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let actions = try #require(json.value(forKeyPath: "text.format.schema.properties.action.enum") as? [String])
        #expect(actions.contains("run_shortcut") == !textOnly)
        #expect(actions.contains("maps") == !textOnly)
        #expect(actions.contains("web_search") == !textOnly)
    }
}

@MainActor @Test func controllerPersistsReturnAndIgnoresLateResults() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let workspace = Workspace(directory: directory)
    var run = GoalRun(goal: "Run", shortcuts: ["Test"])
    try run.apply(GoalAction.parse(#"{"action":"run_shortcut","title":"Test","body":"","message":"","items":[],"operation":""}"#))
    let url = try run.beginAutomation()
    let success = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "x-success" }?.value)
    let callback = try #require(URL(string: success + "?result=hello%20world"))
    try workspace.save(run)
    let controller = GoalController(workspace: workspace)
    let account = Account()
    controller.callback(callback, account: account)
    #expect(try workspace.load().first?.operations?.first?.result == "hello world")
    controller.stop()
    controller.callback(callback, account: account)
    #expect(controller.current?.phase == .stopped)
    #expect(controller.current?.operations?.count == 1)
}
