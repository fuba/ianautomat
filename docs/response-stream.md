# Responses streaming fix

Build 0.1.0 (1) could pause with no counted tokens because Foundation's asynchronous line iterator skipped the empty lines that delimit server-sent events. The event reader now consumes the byte stream and waits for a complete `response.completed` frame before accepting model output.

Goal logs distinguish model refusals, incomplete responses, and malformed stream events. HTTP and streamed API failures include the available status, error code, parameter name, and request ID. Raw error bodies are kept out of the log.

The iPhone app can use notification text supplied as goal input. iOS exposes delivered notifications to the app that sent them, so the iPhone app cannot fetch the contents of Notification Center across apps.

## HTTP 200 with an unexpected Content-Type

Build 0.2.0 (4) checks the response body before rejecting a successful HTTP response. Earlier builds stopped before reading any bytes when the MIME type differed from text/event-stream. The device report contained the HTTP status only, so the actual payload format remains unknown.

The decoder reads SSE incrementally even with a missing or misleading header. A single JSON response must identify itself as a Responses object and pass the same completion, role, refusal and output checks. HTML, bare action JSON and incomplete responses cannot become actions. The existing four-megabyte limit applies across both paths. Unexpected content is reported with an allowlisted media type and no response text.
