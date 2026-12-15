import Foundation

enum HTMLDocument {
    static func validate(_ html: String) throws -> String {
        let blocked = /(?i)<[\s\/!]*(?:html|head|body|base|title|meta|link|script|noscript|iframe|frame|embed|object|form|textarea|input|select|option|button|portal|template|foreignObject|plaintext|xmp)\b|\s(?:on[a-z]+|contenteditable|autofocus|autoplay|ping|download|srcdoc|target)\s*(?:=|\/?>)|(?:https?|file|javascript|intent):|content:\/\/|@import|\x00/
        guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              html.utf8.count <= 24_000, !html.contains(blocked) else { throw AppError.invalidTool }
        return html
    }

    static func wrap(_ html: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'; frame-src 'none'; object-src 'none'">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <style>:root{color-scheme:light dark}html,body{margin:0;background:transparent;color:CanvasText;font:18px -apple-system}body{padding:16px;overflow-wrap:anywhere}img{max-width:100%}*{box-sizing:border-box}</style>
        </head><body>\(html)</body></html>
        """
    }
}
