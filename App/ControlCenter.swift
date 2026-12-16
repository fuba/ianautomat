import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

@main
struct IanautomatApp: App {
    var body: some Scene {
        WindowGroup { ControlCenter() }
    }
}

struct ControlCenter: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var account = Account.shared
    @AppStorage("shortcutNames") private var shortcutNames = ""
    @State private var controller = GoalController()
    @State private var showingSettings = false
    @State private var showingPlan = false
    @State private var showingAPI = false
    @State private var pickingImage = false
    @State private var photo: PhotosPickerItem?
    @State private var pendingAPI = false
    @State private var apiKey = ""
    @State private var apiModel = ""
    @State private var customModel = ""
    @State private var answer = ""
    @AppStorage("acknowledgedChatGPTPlan") private var acknowledgedChatGPTPlan = false
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    composer
                    if !account.connected || account.models.isEmpty { connection }
                    if let run = controller.current, run.phase == .approval, let operation = run.pending {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(operation.label).font(.headline).textSelection(.enabled)
                            if !operation.input.isEmpty { Text(operation.input).textSelection(.enabled) }
                            if operation.kind == .run_shortcut {
                                Text("The shortcut result will be saved and sent to OpenAI.").font(.callout)
                            } else if operation.kind == .web_search {
                                Text("This search opens Google.").font(.callout)
                            }
                            Button("Run action") { Task { await controller.launch() } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    if let question = controller.current?.question, controller.current?.phase == .waiting {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(question).textSelection(.enabled)
                            TextField("Your answer", text: $answer, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("goal-answer")
                            Button("Send answer") {
                                editing = false
                                controller.answer(answer, account: account)
                                answer = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                      answer.utf8.count > 8_000 || !account.connected || account.busy ||
                                      controller.importingImage || account.models.isEmpty)
                        }
                    }
                    if let error = controller.error {
                        Text(error).font(.footnote)
                    }
                    if let run = controller.current { runSummary(run) }
                    history
                }
                .padding(16)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("ianautomat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") {
                        editing = false
                        showingSettings = true
                    }.labelStyle(.iconOnly)
                }
            }
            .sheet(isPresented: $showingSettings, onDismiss: {
                if pendingAPI { pendingAPI = false; showingAPI = true }
            }) { settings }
            .sheet(isPresented: $showingAPI, onDismiss: { apiKey = ""; apiModel = "" }) { apiSettings }
            .fileImporter(isPresented: $pickingImage, allowedContentTypes: [.image]) { result in
                if case .success(let url) = result {
                    Task { await controller.attachImage { try await GoalScreenshot.read(url) } }
                }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    await controller.attachImage {
                        guard let data = try await item.loadTransferable(type: Data.self) else { throw AppError.invalidImage }
                        return try await GoalScreenshot.read(data)
                    }
                    photo = nil
                }
            }
            .alert("You’re using your ChatGPT plan", isPresented: $showingPlan) {
                Button("Got it") { acknowledgedChatGPTPlan = true }
            } message: {
                Text("Eligible requests use your ChatGPT plan. You can manage usage in ChatGPT settings.")
            }
            .navigationDestination(for: UUID.self) { id in
                if let run = controller.history.first(where: { $0.id == id }) {
                    ScrollView {
                        runSummary(run)
                            .padding(16)
                            .frame(maxWidth: 620)
                            .frame(maxWidth: .infinity)
                    }
                    .navigationTitle("Goal run")
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .navigationDestination(for: ToolRoute.self) { route in
                if let run = controller.history.first(where: { $0.id == route.run }),
                   let artifact = run.artifacts.first(where: { $0.id == route.artifact }) {
                    if artifact.kind == .html { HTMLToolView(artifact: artifact, screenshot: run.screenshot) }
                    else { ToolView(artifact: artifact) { controller.update($0, in: route.run) } }
                }
            }
        }
        .tint(.primary)
        .task {
            controller.load()
            account.load()
            if !account.apiSelected || account.models.isEmpty { await account.reloadModels() }
        }
        .onChange(of: account.connected && !account.apiSelected, initial: true) { _, plan in
            if plan && !acknowledgedChatGPTPlan { showingPlan = true }
        }
        .onOpenURL { controller.callback($0, account: account) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { controller.pause() }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("GOAL").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            TextEditor(text: $controller.draft)
                .font(.body)
                .frame(minHeight: 108, maxHeight: 200)
                .padding(5)
                .scrollContentBackground(.hidden)
                .background(.background, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary.opacity(0.35)).allowsHitTesting(false))
                .accessibilityLabel("Goal")
                .accessibilityIdentifier("goal-editor")
                .disabled(controller.active)
                .focused($editing)
            if controller.draft.utf8.count > 16_000 {
                Text("The goal is too long.").font(.footnote)
            }
            HStack {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Attach screenshot", systemImage: "photo")
                }.disabled(!controller.canEditImage)
                Button("Files", systemImage: "folder") { pickingImage = true }
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                    .disabled(!controller.canEditImage)
                if controller.importingImage { ProgressView() }
                if controller.screenshot != nil {
                    Button("Remove image", systemImage: "xmark") { controller.removeImage() }
                        .labelStyle(.iconOnly).disabled(!controller.canEditImage)
                }
            }.font(.callout)
            if let screenshot = controller.screenshot,
               let image = UIImage(data: screenshot.jpeg) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 150)
                    .accessibilityLabel("Attached screenshot")
            }
            if account.connected {
                modelPicker
                HStack {
                    Text(account.apiSelected ? "Using personal API key" : "Using ChatGPT plan").foregroundStyle(.secondary)
                    Spacer()
                    Link("Manage usage", destination: account.apiSelected ?
                         URL(string: "https://platform.openai.com/usage")! : usageURL)
                }
                .font(.footnote)
            }
            HStack(spacing: 8) {
                Button {
                    editing = false
                    switch controller.current?.phase {
                    case .running: controller.pause()
                    case .paused, .limited: controller.resume(account: account)
                    default: controller.start(account: account)
                    }
                } label: {
                    Label(primaryTitle, systemImage: controller.current?.phase == .running ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(uiColor: .label))
                .foregroundStyle(primaryDisabled ? Color(uiColor: .secondaryLabel) : Color(uiColor: .systemBackground))
                .disabled(primaryDisabled)
                .accessibilityIdentifier("start-goal")

                Button {
                    answer = ""
                    controller.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill").labelStyle(.iconOnly)
                        .frame(minWidth: 36, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .disabled(!controller.active)
                .accessibilityIdentifier("stop-goal")
            }
        }
    }

    private let usageURL = URL(string: "https://chatgpt.com/#settings/Usage")!

    private var primaryTitle: LocalizedStringKey {
        switch controller.current?.phase {
        case .approval: "Confirm action"
        case .external: "Waiting for app"
        case .waiting: "Waiting for your answer"
        case .running: "Pause"
        case .paused: "Resume"
        case .limited: "Continue"
        default: "Run goal"
        }
    }

    private var primaryDisabled: Bool {
        if controller.current?.phase == .running { return false }
        if let phase = controller.current?.phase, phase.active && !phase.resumable { return true }
        return !account.connected || account.models.isEmpty || account.busy || controller.importingImage ||
            (!controller.active && !controller.canStart)
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !account.connected {
                Text("Your goal, replies and attached screenshot content are sent to OpenAI.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if account.busy {
                    ProgressView("Connecting…")
                    if account.isSigningIn {
                        Button("Cancel sign-in") { account.cancelSignIn() }
                    }
                } else {
                    Button("Continue with ChatGPT") {
                        editing = false
                        Task { await account.signIn(profile: account.active) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("connect-chatgpt")
                    Button("Use personal API key") { showingAPI = true }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("configure-api")
                }
            } else if account.busy {
                ProgressView("Loading models…")
            } else {
                Button("Reload models") { Task { await account.reloadModels() } }
                    .buttonStyle(.bordered)
            }
            if let error = account.error { Text(error).font(.footnote) }
        }
    }

    private var modelPicker: some View {
        ModelChooser(account: account)
            .disabled(controller.current?.phase == .running || account.busy || account.models.isEmpty)
    }

    private var apiSettings: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("API key", text: $apiKey)
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("api-key")
                    TextField("Model ID (optional)", text: $apiModel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("api-model")
                    Text("API requests use your OpenAI API billing. An explicit model ID also works with keys that cannot list models.")
                        .font(.footnote)
                    if let error = account.error { Text(error).font(.footnote) }
                    if account.busy { ProgressView("Connecting…") }
                }
            }
            .navigationTitle("Personal API key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingAPI = false }.disabled(account.busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await account.configureAPI(key: apiKey, model: apiModel)
                            if account.apiSelected && account.error == nil { showingAPI = false }
                        }
                    }
                    .disabled(account.busy || !ModelCatalog.validKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines)))
                }
            }
        }
        .interactiveDismissDisabled(account.busy)
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    if account.apiSelected {
                        Text("Using personal API key")
                        TextField("Model ID", text: $customModel)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Use model") { account.chooseAPIModel(customModel) }
                            .disabled(!ModelCatalog.validID(customModel.trimmingCharacters(in: .whitespacesAndNewlines)))
                        Button("Remove API key", role: .destructive) {
                            account.forgetAPI()
                            Task { await account.reloadModels() }
                        }
                    } else if let profile = account.active, account.connected {
                        Text(profile.label).textSelection(.enabled)
                        Button("Reconnect ChatGPT") { Task { await account.signIn(profile: profile) } }
                        Link("Manage usage", destination: usageURL)
                        Button("Sign out", role: .destructive) { Task { await account.signOut() } }
                    }
                    ForEach(account.saved.profiles.filter { $0.id != account.saved.active }) { profile in
                        Button(profile.label) { Task { await account.activate(profile) } }
                    }
                    if account.saved.api != nil && !account.apiSelected {
                        Button("Use saved API key") { account.activateAPI() }
                    }
                    Button("Use personal API key") { pendingAPI = true; showingSettings = false }
                    Button("Continue with ChatGPT") { Task { await account.signIn(profile: account.active) } }
                    if account.isSigningIn { Button("Cancel sign-in") { account.cancelSignIn() } }
                    if let error = account.error { Text(error).font(.footnote) }
                }
                .disabled(controller.active || (account.busy && !account.isSigningIn))

                if account.connected {
                    Section("Model") {
                        modelPicker
                        Button("Reload models") { Task { await account.reloadModels() } }
                    }.disabled(controller.current?.phase == .running || account.busy)
                }

                Section {
                    TextField("Shortcut names", text: $shortcutNames, axis: .vertical)
                        .lineLimit(3...10).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .accessibilityIdentifier("shortcut-names")
                } header: {
                    Text("Shortcuts")
                } footer: {
                    Text("Enter installed shortcut names, one per line. Names are shared with OpenAI. Review each action before it runs.")
                }.disabled(controller.active)
                Section("Goal") {
                    Stepper("Step limit \(controller.stepLimit)", value: $controller.stepLimit, in: 1...100)
                }
                .disabled(controller.active)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { showingSettings = false } }
            }
        }
    }

    private func runSummary(_ run: GoalRun) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(run.phase.title).font(.headline)
                Spacer()
                Text("Steps \(run.steps) · Tokens \(run.tokens)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if !run.artifacts.isEmpty {
                VStack(spacing: 0) {
                    ForEach(run.artifacts) { artifact in
                        if artifact.id != run.artifacts.first?.id { Divider() }
                        NavigationLink(value: ToolRoute(run: run.id, artifact: artifact.id)) {
                            HStack(spacing: 12) {
                                Image(systemName: artifact.kind.icon).frame(width: 24)
                                VStack(alignment: .leading) {
                                    Text(artifact.title)
                                    Text(artifact.kind.title).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
                            }.frame(minHeight: 50).padding(.horizontal, 12)
                        }.buttonStyle(.plain)
                    }
                }
                .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
            }
            if !run.logs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("LOG").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        ShareLink(item: run.transcript) {
                            Label("Share log", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    Text(run.logs.joined(separator: "\n"))
                        .font(.footnote)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        let previous = controller.history.filter { $0.id != controller.current?.id }
        if !previous.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("History").font(.headline).padding(.bottom, 8)
                ForEach(previous) { run in
                    if run.id != previous.first?.id { Divider() }
                    NavigationLink(value: run.id) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(run.goal)
                                Text(run.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward").font(.caption)
                        }.padding(.vertical, 9).frame(minHeight: 44)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

private struct ToolRoute: Hashable {
    let run: UUID
    let artifact: UUID
}

private struct ToolView: View {
    let artifact: Artifact
    let onChange: (Artifact) -> Void
    @State private var values = ""
    @State private var result: Double?
    @State private var calculationError = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !artifact.body.isEmpty { Text(artifact.body).textSelection(.enabled) }
                if artifact.kind == .checklist {
                    ForEach(artifact.items.indices, id: \.self) { index in
                        Button {
                            var next = artifact
                            if !next.checked.insert(index).inserted { next.checked.remove(index) }
                            onChange(next)
                        } label: {
                            Label(artifact.items[index], systemImage: artifact.checked.contains(index) ? "checkmark.square" : "square")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(artifact.checked.contains(index) ? .isSelected : [])
                    }
                }
                if let operation = artifact.operation {
                    Text(operation.title).font(.headline)
                    TextField("Numbers separated by spaces or commas", text: $values, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: values) { _, _ in result = nil; calculationError = false }
                    Button("Calculate") {
                        do {
                            let entries = values.split { $0.isWhitespace || $0 == "," }
                            let numbers = entries.compactMap { Double($0) }
                            guard entries.count == numbers.count else { throw AppError.invalidNumbers }
                            result = try operation.evaluate(numbers)
                            calculationError = false
                        } catch {
                            result = nil
                            calculationError = true
                        }
                    }.buttonStyle(.bordered)
                    if let result { Text(result.formatted(.number.precision(.significantDigits(1...15)))).textSelection(.enabled) }
                    if calculationError { Text(AppError.invalidNumbers.localizedDescription).font(.footnote) }
                }
            }
            .padding(16)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(artifact.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: artifact.exportText) {
                    Label("Share tool", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                }
            }
        }
    }
}

private struct ModelChooser: View {
    let account: Account
    @State private var presented = false
    @State private var query = ""

    var body: some View {
        Button {
            query = ""
            presented = true
        } label: {
            Label(account.models.first { $0.slug == account.selectedModel }?.displayName ??
                  account.selectedModel, systemImage: "chevron.up.chevron.down")
                .multilineTextAlignment(.leading).frame(minHeight: 44)
        }
        .accessibilityIdentifier("model-picker")
        .sheet(isPresented: $presented) {
            NavigationStack {
                List(account.models.filter { query.isEmpty || $0.slug.localizedCaseInsensitiveContains(query)
                    || $0.displayName.localizedCaseInsensitiveContains(query) }) { model in
                    Button {
                        account.selectedModel = model.slug
                        presented = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(model.displayName)
                                if model.displayName != model.slug { Text(model.slug).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if model.slug == account.selectedModel { Image(systemName: "checkmark") }
                        }
                    }
                }
                .searchable(text: $query)
                .navigationTitle("Model")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Cancel") { presented = false } }
            }
        }
    }
}
