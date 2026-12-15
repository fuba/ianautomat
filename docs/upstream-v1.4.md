# anautomat v1.4 parity

The source baseline is [fuba/anautomat v1.4.0](https://github.com/fuba/anautomat/tree/466dc16), covering commits 6fe76ff, 9f00f62 and 466dc16 since the original v1.2.0 port.

| Upstream change | iPhone implementation |
| --- | --- |
| Personal OpenAI API keys | Separate Keychain credentials, API billing disclosure, saved connection switching, explicit model IDs for restricted keys |
| Shared model selection | A searchable model picker on the composer and in Settings, bounded catalogs, duplicate filtering, selected connection/model captured for each execution |
| Goal questions | The model can ask one question, pause for a reply, and continue the same saved goal with the reply in context |
| Adaptive vision | Screenshots selected from Photos or Files are resized and OCR runs on-device. Text is sent first when sufficient. The model can request the image for visual details |
| HTML overlays | A saved HTML document opens inside the app with native navigation, sharing, a switch to show the screenshot behind the page and local media attachment |
| Local playback | User-selected MP4, MOV, MP3, WAV and M4A files play in native controls. Playback starts with the user's action and pauses in the background |

iOS does not provide Android AccessibilityService or cross-app overlays. Gestures mapped to another app, pass-through windows and automatic screen capture depend on those Android facilities. ianautomat uses user-provided screenshots and app-contained documents for the corresponding input and output.

HTML has JavaScript disabled, a restrictive Content Security Policy, network-blocking WebKit rules, and a navigation delegate. Credentials and native APIs are never exposed to the document. Local media is copied to a protected temporary file and removed when the document closes. It is not sent to OpenAI.

Existing goals, notes, checklists, calculators and ChatGPT registrations decode without a migration. Questions, replies and screenshots are saved with the goal. Logs contain the question and the submitted answer and can be shared from the log toolbar.

An explicit API model ID permits saving a restricted key without calling the models endpoint. The first goal request determines whether that key can use the model. Other connections and credentials are retained when a new configuration fails.

## Verification for 0.2.0 (3)

The iPhone simulator passed 24 unit and integration tests and three UI tests. The suite exercises WebKit rendering with page JavaScript disabled, OCR on an actual rasterized image, the outgoing Responses request, image replacement during a pending question, persistence, Keychain access, API setup, the system sign-in prompt and draft recovery.

To check the notification workflow on a phone, attach a cropped Notification Center screenshot from Photos and ask for a haiku based on the visible notifications. If a question appears, type a reply or replace the screenshot and send a reply. Completed and stopped goals clear the composer's attachment. The saved goal retains the screenshot. Review screenshots for private data before attaching them.

Authenticated inference and playback of a user-selected media file still require a device smoke test.
