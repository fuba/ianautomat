# ianautomat

ianautomat runs a goal against the OpenAI Responses API and saves the resulting notes, checklists, and calculators as native tools. The control center supports pause, resume, stop, questions and replies, step limits, local history, and sharing. Goals can also produce an HTML document with local media playback. Checklists and calculators can be used offline after creation. The goal composer uses the system keyboard, including dictation when enabled. Goals can launch registered Apple shortcuts and use their text output, or open a Maps or Google search after confirmation. Shortcuts can also send goals, images and text to ianautomat and receive text back. See [iPhone automation](docs/automation.md).

Requires iOS 17.4 or later. This project is the iPhone counterpart to [fuba/anautomat](https://github.com/fuba/anautomat). This port uses the iOS app sandbox and public frameworks. Other apps' screens, arbitrary taps, floating controls, and Android's Starlark device APIs are unavailable. A goal that needs them stops with a blocked result. To chain ianautomat with actions from other apps, use the Shortcuts app.

See the [anautomat v1.4 feature mapping](docs/upstream-v1.4.md) for the upstream changes reflected in this version.

## Account and data

Use **Continue with ChatGPT** and approve ChatGPT plan usage. The app opens an iOS authentication session and accepts the OpenAI loopback callback only on the phone. It verifies the ID token and stores each registration in the device Keychain. Goals, generated tool titles, and requests are sent directly to OpenAI. Generated tool contents, titles, user replies and recognized screenshot text provide context to subsequent model requests. Goals, screenshots, tools and logs are saved in protected app storage. Share exports explicitly through iOS. Alternatively, choose **Use personal API key**. API keys are kept separately in Keychain and use OpenAI API billing. Leave the model ID blank to load available models, or enter a model ID for a key without model-list permission. Select the model on the main screen or in Settings.

Attach a screenshot from Photos or Files to give the goal visual context. The app recognizes text on the device and sends an image when visual details are needed. Goals, replies and screenshot content go directly to OpenAI. Saved HTML documents can play user-selected local media inside native playback controls.

The app uses Apple's operating-system cryptography and networking frameworks and has no third-party runtime dependencies.

## Build and test

Install Xcode and XcodeGen. Run these from the repository root, using an installed simulator from `xcrun simctl list devices`.

```sh
xcodegen generate
xcodebuild -project ianautomat.xcodeproj -scheme ianautomat \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath build/ios-test -parallel-testing-enabled NO test
```

The tests cover OAuth state and PKCE, a real loopback TCP callback, RS256 signature and OIDC claims, iOS Keychain storage, streaming completion, tool validation, arithmetic, history, the system authentication prompt, and draft recovery after relaunch. A signed-in ChatGPT session or personal API key is required to verify real model selection and inference end to end.

## TestFlight

See the [internal TestFlight instructions](docs/testflight.md).

## License

[MIT](LICENSE). The app icon uses the original anautomat [mark](design/android-use-icon.svg).
