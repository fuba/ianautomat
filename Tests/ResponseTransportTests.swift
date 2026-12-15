import Foundation
import Testing
@testable import ianautomat

private let completed = #"{"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"初霜や"}]}]}}"#

private func parse(_ input: String) throws -> ResponseResult {
    var stream = ResponseStream()
    for byte in input.utf8 {
        try stream.receive(byte)
        if stream.completed { break }
    }
    return try stream.result()
}

@Test func streamDispatchesSeparateFramesAndPreservesJapaneseText() throws {
    for newline in ["\n", "\r\n", "\r"] {
        let lines = [
            "\u{FEFF}: keep-alive", "",
            "event: response.created", #"data: {"type":"response.created"}"#, "",
            "event: response.completed", "data: " + completed, "", ""
        ]
        let result = try parse(lines.joined(separator: newline))
        #expect(result.text == "初霜や")
        #expect(result.tokens == nil)
    }
}

@Test func streamJoinsDataLinesAndDiscardsAnUnterminatedEvent() throws {
    let line = completed.replacingOccurrences(of: ",\"response\"", with: ",\ndata: \"response\"")
    #expect(try parse("data: " + line + "\n\n").text == "初霜や")
    #expect(throws: AppError.interrupted) { try parse("data: " + completed + "\n") }
    #expect(throws: AppError.interrupted) {
        try parse(#"data: {"type":"response.output_text.delta","delta":"partial"}"# + "\n\n")
    }
}

@Test func streamDistinguishesIncompleteRefusedAndRejectedRequests() throws {
    #expect(throws: AppError.incomplete) {
        try parse(#"data: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}"# + "\n\n")
    }
    #expect(throws: AppError.refused) {
        try parse(#"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"refusal","refusal":"Private text"}]}]}}"# + "\n\n")
    }
    let rejected = #"{"error":{"code":"subscription_sharing_unsupported_capability","param":"text.format","message":"Private response text"}}"#
    let error = ResponseFailure(status: 400, requestID: "req_example", body: Data(rejected.utf8))
    #expect(error.code == "subscription_sharing_unsupported_capability")
    #expect(error.parameter == "text.format")
    #expect(error.localizedDescription.contains("req_example"))
    #expect(!error.localizedDescription.contains("Private response text"))
    #expect(!error.retryable)
}

private func decodeBody(_ body: String, mime: String?) throws -> ResponseResult {
    var decoder = ResponseBody(status: 200, mime: mime, requestID: "req_test")
    for byte in body.utf8 {
        try decoder.receive(byte)
        if decoder.completed { break }
    }
    return try decoder.result()
}

@Test func validEventsSurviveMissingOrMisleadingContentType() throws {
    for mime in [nil, "text/plain", "application/octet-stream", "application/json", "text/event-stream"] {
        let body = "\u{FEFF}: hello\r\nevent: response.completed\r\ndata: " + completed + "\r\n\r\n"
        #expect(try decodeBody(body, mime: mime).text == "初霜や")
    }
}

@Test func jsonRequiresACompletedAssistantResponse() throws {
    let response = #"{"object":"response","status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"雪の朝"}]}],"usage":{"total_tokens":19}}"#
    let result = try decodeBody(" \n" + response, mime: "application/json")
    #expect(result.text == "雪の朝")
    #expect(result.tokens == 19)
    #expect(throws: AppError.incomplete) {
        try decodeBody(#"{"object":"response","status":"incomplete","output":[]}"#, mime: nil)
    }
    #expect(throws: ResponseFailure.self) { try decodeBody(#"{"action":"done"}"#, mime: nil) }
}

@Test func unexpectedSuccessBodiesDoNotLeakOrTriggerRetries() throws {
    for body in ["<html>private data</html>\ndata: " + completed + "\n\n",
                 #"{"error":{"code":"insufficient_quota","message":"private data"}}"#] {
        do {
            _ = try decodeBody(body, mime: "text/html")
            Issue.record("Unexpected success")
        } catch let failure as ResponseFailure {
            #expect(!failure.retryable)
            #expect(failure.localizedDescription.contains("HTTP 200"))
            #expect(!failure.localizedDescription.contains("private data"))
            if body.hasPrefix("<") { #expect(failure.localizedDescription.contains("text/html")) }
            else { #expect(failure.code == "insufficient_quota") }
        }
    }
}
