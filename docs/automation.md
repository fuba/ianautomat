# iPhone automation

## Run an existing shortcut from a goal

1. Create or open a shortcut in Apple's Shortcuts app. For a first test, use a shortcut named Uppercase that changes Shortcut Input to uppercase and outputs the text.
2. In ianautomat Settings, enter the exact shortcut name under Shortcuts, one name per line. Start a new goal. Up to 32 names of 100 characters each are passed to OpenAI.
3. Try “Run Uppercase on hello and put the result in a note.” Check the name and input, then tap Run action. iOS may ask for permission to open the app.
4. Shortcuts runs the selected workflow. Its text output is saved in the current goal and included in subsequent requests to OpenAI. A successful callback resumes the goal when the app still has its connection and step budget. After a cold launch or exhausted budget, tap Resume. A cancellation stops the goal. If the shortcut never returns, Stop clears the pending request.

Only register trusted shortcuts. Each can use its own permissions and have side effects. Do not pass secrets in either direction. The app uses [Apple's x-callback-url protocol](https://support.apple.com/guide/shortcuts/apdcd7f20a6f/ios). Callback identifiers are single-use. A callback cannot independently initiate a new action. Inputs are limited to 4,000 UTF-8 bytes and returned text to 16,000 bytes. iOS may impose shorter URL limits.

## Use ianautomat inside Shortcuts

Connect an account and choose a model in ianautomat. In Shortcuts, add **Process text or image** from ianautomat. Supply the goal and optionally text or an image file. The action sends the supplied context to OpenAI and returns text for the next action. It can request the image after local OCR. It cannot invoke another shortcut itself.

For a notification haiku, use a screenshot where the relevant notifications are visible. Pass it to **Process text or image** with the goal “写っている通知だけをまとめて俳句を一句作って” and pass the output to **Show Result**. A screenshot can contain private information. Check what is visible before sending it. The action cannot read other apps' delivered notifications or tap through their screens.

## Search without setup

Ask the app to open a location search in Apple Maps or a web search on Google. Review the query before opening. The goal ends when iOS opens the destination. No search results are read back.
