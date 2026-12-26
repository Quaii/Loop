import SwiftUI

/// Who answers, with everything that is set up at a glance. Each service has a page of its own.
struct CoachSettings: View {
    @AppStorage(CoachService.key) private var service = CoachService.none
    @AppStorage(Coach.looksUpKey) private var looksUp = true
    @State private var line = UserDefaults.standard.object(forKey: Coach.lineKey) as? Bool
    /// The services that are set up. Looking into the Keychain takes a moment, so it is done once per visit.
    @State private var ready: Set<CoachService> = []

    var body: some View {
        SettingsForm(Text("Coach"), mood: .dusk) {
            SettingsSection {
                if CoachService.hasApple { ChoiceRow(isPicked: service == .apple) { service = .apple } label: { words("Apple Intelligence", tr("Free and private")) { SolidIcon(name: "sparkles", size: 38) } } }
                ChoiceRow(isPicked: service == .none) { service = .none } label: { words(tr("Off"), tr("No coach")) { SolidIcon(name: "moon.zzz.fill", size: 38) } }
            }
            SettingsSection("With your account") { ForEach(CoachService.allCases.filter(\.hasSignIn)) { row($0) } }
            SettingsSection("With an API key") { ForEach(CoachService.allCases.filter { $0.isRemote && !$0.hasSignIn }) { row($0) } }
            if service != .none {
                SettingsSection {
                    Toggle("Look things up", isOn: $looksUp).switchTint()
                    Toggle("A line on Home", isOn: Binding { line ?? (service == .apple) } set: { line = $0; UserDefaults.standard.set($0, forKey: Coach.lineKey) }).switchTint()
                } footer: { if service.isRemote { Text("Looking up lets the coach fetch older days, workouts and trends by itself, which then go to \(service.name) too. The line on Home asks once every morning.") } else { Text("Lets the coach look at older days by itself. The line on Home is made once every morning.") } }
            }
        }
        .onAppear { ready = Set(CoachService.allCases.filter { $0.isRemote && CoachAccount.saved($0).isUsable($0) }) }
    }

    private func row(_ s: CoachService) -> some View {
        PageLink { CoachAccountPage(service: s) } label: {
            HStack(spacing: 8) {
                words(s.name, detail(s)) { ServiceLogo(service: s) }
                if service == s { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityLabel("In use") }
            }
        }
    }
    private func detail(_ s: CoachService) -> String? {
        if ready.contains(s) { return tr("Connected") }
        switch s { case .chatgpt: return tr("With your Plus or Pro plan"); case .grok: return tr("With your SuperGrok or X Premium plan"); case .openrouter: return tr("Many models, one account"); case .custom: return tr("Your own address"); default: return nil }
    }
    private func words(_ title: String, _ detail: String?, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 13) {
            icon()
            VStack(alignment: .leading, spacing: 2) { Text(verbatim: title).fontWeight(.medium); if let detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary) } }.lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
    }
}

/// The logo of a service on a white tile, because most logos are drawn for a white background.
struct ServiceLogo: View {
    let service: CoachService
    var size: CGFloat = 38
    var body: some View {
        Group {
            if let logo = service.logo { Image(logo).resizable().scaledToFit().frame(width: size * 0.62, height: size * 0.62) }
            else { Image(systemName: "server.rack").font(.system(size: size * 0.42)).foregroundStyle(.black) }
        }
        .frame(width: size, height: size).background(.white).clipShape(.rect(cornerRadius: size * 0.26))
        .overlay { RoundedRectangle(cornerRadius: size * 0.26).strokeBorder(Color.primary.opacity(0.12)) }.accessibilityHidden(true)
    }
}

/// Signing in or a key, the model, and what is sent.
private struct CoachAccountPage: View {
    let service: CoachService
    @Environment(Model.self) private var model
    @AppStorage(CoachService.key) private var used = CoachService.none
    @State private var account: CoachAccount
    @State private var saved: CoachAccount
    @State private var plan: ChatGPT.Session?
    @State private var grok: GrokPlan.Session?
    @State private var isWorking = false
    @State private var works = false
    @State private var problem: String?
    @State private var isRemoving = false

    init(service: CoachService) {
        self.service = service
        let a = CoachAccount.saved(service)
        _account = State(initialValue: a); _saved = State(initialValue: a)
        _plan = State(initialValue: service == .chatgpt ? ChatGPT.session : nil); _grok = State(initialValue: service == .grok ? GrokPlan.session : nil)
    }

    private var isReady: Bool { switch service { case .chatgpt: plan?.tokens != nil; case .grok: grok != nil || !account.key.isEmpty; case .custom: !account.address.isEmpty; default: !account.key.isEmpty } }

    var body: some View {
        SettingsForm(Text(verbatim: service.name), mood: .dusk) {
            ServiceLogo(service: service, size: 72).frame(maxWidth: .infinity)
            if service == .chatgpt { planCard }
            if service == .grok { grokCard }
            if service == .openrouter, account.key.isEmpty { signIn(tr("Sign in with \(service.name)")) { account.key = try await OpenRouter.signIn(); try await begin() } }
            if service != .chatgpt, grok == nil { keyCard }
            if isReady {
                SettingsSection {
                    Toggle("Use for the coach", isOn: Binding { used == service } set: { save(); used = $0 ? service : .none }).switchTint()
                    PageLink { CoachModels(service: service, account: account, name: $account.model) } label: { LabeledContent("Model") { Text(verbatim: account.model.isEmpty ? tr("Choose a model") : account.model).lineLimit(1).truncationMode(.middle) } }
                } footer: { Text("Entries like cycle, mood and blood tests are never sent. Keys and sign-ins stay in the Keychain of this iPhone.") }
                SettingsSection { PageLink { SentWithEach(service: service) } label: { Text("What is sent") } }
            }
            if service != .chatgpt, grok == nil, saved != CoachAccount(service) { SettingsSection { Button("Remove", role: .destructive) { isRemoving = true } } }
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .onChange(of: account) { works = false; problem = nil }
        .task(id: account) { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { save() } }
        .onDisappear(perform: save)
        .confirmationDialog("Remove \(service.name)?", isPresented: $isRemoving, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { Keychain.remove("coach-\(service.rawValue)"); account = CoachAccount(service); saved = account; if used == service { used = .none } }
        } message: { Text("The key is deleted from this iPhone.") }
    }

    @ViewBuilder private var trouble: some View { if let problem { Text(verbatim: problem).foregroundStyle(.red) } }

    @ViewBuilder private var planCard: some View {
        if let plan, plan.tokens != nil {
            SettingsSection {
                LabeledContent("Account") { Text(verbatim: plan.email ?? "ChatGPT").lineLimit(1).minimumScaleFactor(0.7) }
                Link("Manage usage", destination: ChatGPT.usage)
                Button("Sign out", role: .destructive) { self.plan?.tokens = nil; if used == service { used = .none }; Task { await ChatGPT.shared.signOut() } }
            } footer: { trouble }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                signIn(tr("Continue with ChatGPT")) { try await connect() }
                if plan?.email != nil { Button("Use another account") { attempt { try await connect(another: true) } }.buttonStyle(.plain).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).disabled(isWorking) }
                trouble.font(.footnote).padding(.horizontal, 6)
            }
        }
    }

    @ViewBuilder private var grokCard: some View {
        if let grok {
            SettingsSection {
                LabeledContent("Account") { Text(verbatim: grok.email ?? "Grok").lineLimit(1).minimumScaleFactor(0.7) }
                Button("Sign out", role: .destructive) { self.grok = nil; if used == service, account.key.isEmpty { used = .none }; Task { await GrokPlan.shared.signOut() } }
            } footer: { trouble }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                signIn(tr("Sign in with \(service.name)")) { try await GrokPlan.shared.signIn(); grok = GrokPlan.session; try await begin() }
                Text("Uses your SuperGrok or X Premium plan. xAI's page may call the app Grok Build.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var keyCard: some View {
        SettingsSection {
            if service == .custom { TextField("Address", text: $account.address).keyboardType(.URL) }
            SecureField("API key", text: $account.key)
            if let page = service.keyPage { Link("Get a key from \(service.name)", destination: page) }
            Button { attempt { try await begin() } } label: { HStack { Text("Check"); Spacer(); if isWorking { ProgressView().controlSize(.small) } else if works { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("It works") } } }.disabled(isWorking || !isReady)
        } footer: {
            if problem != nil { trouble }
            else if service == .claude { Text("Max, Ultra and Team plans include monthly API credits. [Get them on claude.ai](https://claude.ai/settings/billing)") }
            else if service == .custom { Text("For example http://192.168.1.10:1234/v1. The key is optional.") }
        }
    }

    /// In the look OpenAI wants for this button: the logo and the words, black on white or the other way round.
    private func signIn(_ title: String, _ work: @escaping () async throws -> Void) -> some View {
        Button { attempt(work) } label: {
            HStack(spacing: 10) {
                if isWorking { ProgressView().tint(Color(.systemBackground)) } else { Image(service.logo ?? "").renderingMode(.template).resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true) }
                Text(verbatim: title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Color(.systemBackground)).padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 52).background(Color.plain, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(CardButtonStyle()).disabled(isWorking)
    }

    private func connect(another: Bool = false) async throws { try await ChatGPT.shared.signIn(another: another); plan = ChatGPT.session; try await begin() }

    /// Whoever sets one up wants to use it, so it answers from now on when nobody else does.
    private func begin() async throws {
        save()
        // A server of one's own may not say what it has.
        do {
            let offered = try await account.models(service)
            // The plan may not include the model the app would choose.
            if let first = offered.first, account.model.isEmpty || service.hasSignIn && service != .openrouter && !offered.contains(where: { $0.id == account.model }) { account.model = first.id }
        } catch { if CoachAccount.usesPlan(service) == false { throw error } }
        save()
        if used == .none || used == .apple || CoachAccount.usesPlan(service) { used = service }
        // Shown after the changes above were noticed.
        Task { works = true }
    }
    private func save() {
        account.key = account.key.trimmingCharacters(in: .whitespacesAndNewlines)
        if account != saved { account.save(service); saved = account }
    }
    private func attempt(_ work: @escaping () async throws -> Void) {
        save(); isWorking = true; problem = nil
        Task {
            // Whoever closes the sign-in page knows that nothing happened.
            do { try await work() } catch is CancellationError {} catch { problem = error.localizedDescription }
            isWorking = false
        }
    }
}

private struct SentWithEach: View {
    let service: CoachService
    @Environment(Model.self) private var model
    var body: some View {
        SettingsForm(Text("What is sent"), mood: .dusk) {
            SettingsSection { Text(verbatim: Coach.summary(model)).font(.caption2.monospaced()).foregroundStyle(.secondary).environment(\.layoutDirection, .leftToRight) } footer: { Text("This goes to \(service.name) with each question and the talk so far. If the coach looks things up, older days follow.") }
        }
    }
}

/// The models of one service, to pick one.
private struct CoachModels: View {
    let service: CoachService, account: CoachAccount
    @Binding var name: String
    @Environment(\.dismiss) private var dismiss
    @State private var found: [CoachModel] = []
    @State private var isLoading = true
    @State private var problem: String?
    @State private var query = ""
    @State private var own = ""
    /// A page with hundreds of rows would be slow, and nobody reads that far.
    private static let most = 60

    var body: some View {
        let words = query.lowercased().split(separator: " "), matching = found.filter { m in words.allSatisfy { "\(m.title ?? "") \(m.id)".lowercased().contains($0) } }
        SettingsForm(Text("Model"), mood: .dusk) {
            if found.count > 12 { SettingsSection { TextField("Search models", text: $query).submitLabel(.done) } }
            SettingsSection {
                ForEach(matching.prefix(Self.most)) { m in ChoiceRow(isPicked: m.id == name) { name = m.id; dismiss() } label: { Text(verbatim: m.title ?? m.id).lineLimit(1).truncationMode(.middle) } }
                if isLoading { HStack(spacing: 12) { ProgressView().controlSize(.small); Text("Loading the models").foregroundStyle(.secondary) } }
                if !found.isEmpty, matching.isEmpty { Text("No models match").foregroundStyle(.secondary) }
            } footer: { if let problem { Text(verbatim: problem).foregroundStyle(.red) } }
            if service == .custom || problem != nil {
                SettingsSection { TextField("Name of the model", text: $own).submitLabel(.done).onSubmit(useOwn); Button("Use this model", action: useOwn).disabled(own.isEmpty) }
            }
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .task {
            do {
                let new = try await account.models(service)
                // The chosen one is in the list too, even if the service no longer mentions it.
                found = name.isEmpty || new.contains { $0.id == name } ? new : [CoachModel(id: name)] + new
            } catch is CancellationError {} catch { problem = error.localizedDescription; own = name }
            isLoading = false
        }
    }
    private func useOwn() { let t = own.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { name = t; dismiss() } }
}
