import Analytics
import Engine
import Foundation
import FoundationModels
import Observation
import SwiftUI
import Vault

/// Who answers. Everyone but the iPhone itself is asked with the person's own plan or key.
enum CoachService: String, CaseIterable, Identifiable, Codable {
    case none, apple, chatgpt, grok, openrouter, claude, openai, gemini, mistral, custom
    static let key = "coachService"
    var id: Self { self }
    var name: String { switch self { case .none: tr("Off"); case .apple: tr("On this iPhone"); case .chatgpt: "ChatGPT"; case .grok: "Grok"; case .claude: "Claude"; case .openai: "OpenAI"; case .gemini: "Google Gemini"; case .mistral: "Mistral"; case .openrouter: "OpenRouter"; case .custom: tr("Your own server") } }
    var address: String {
        switch self {
        case .claude: "https://api.anthropic.com/v1"; case .openai, .chatgpt: "https://api.openai.com/v1"; case .grok: GrokPlan.keyAddress; case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"; case .mistral: "https://api.mistral.ai/v1"; case .openrouter: "https://openrouter.ai/api/v1"; default: ""
        }
    }
    var model: String { switch self { case .claude: "claude-opus-5-6"; case .openai, .chatgpt: "gpt-6.2-sol"; case .grok: "grok-4.7"; case .gemini: "gemini-helium"; case .mistral: "mistral-medium-latest"; case .openrouter: "~openai/gpt-sol-latest"; default: "" } }
    var keyPage: URL? { switch self { case .claude: URL(string: "https://platform.claude.com/settings/keys"); case .openai: URL(string: "https://platform.openai.com/api-keys"); case .grok: URL(string: "https://console.x.ai/team/default/api-keys"); case .gemini: URL(string: "https://aistudio.google.com/apikey"); case .mistral: URL(string: "https://console.mistral.ai/api-keys"); case .openrouter: URL(string: "https://openrouter.ai/settings/keys"); default: nil } }
    var isRemote: Bool { self != .none && self != .apple }
    /// Signing in is enough, without making a key.
    var hasSignIn: Bool { [.chatgpt, .grok, .openrouter].contains(self) }
    var logo: String? { switch self { case .none, .apple, .custom: nil; case .chatgpt: "logo-openai"; case .claude: "logo-anthropic"; default: "logo-\(rawValue)" } }
    static var hasApple: Bool { if #available(iOS 26, *) { SystemLanguageModel.default.isAvailable } else { false } }
}

struct CoachAccount: Codable, Equatable {
    var key = "", address: String, model: String
    init(_ s: CoachService) { address = s.address; model = s.model }
    static func saved(_ s: CoachService) -> CoachAccount { Keychain.load("coach-\(s.rawValue)").flatMap { try? JSONDecoder().decode(CoachAccount.self, from: $0) } ?? CoachAccount(s) }
    func save(_ s: CoachService) { if let d = try? JSONEncoder().encode(self) { Keychain.save(d, as: "coach-\(s.rawValue)") } }

    /// Whether it can be asked.
    func isUsable(_ s: CoachService) -> Bool { switch s { case .chatgpt: ChatGPT.isSignedIn; case .grok: GrokPlan.isSignedIn || !key.isEmpty; case .custom: !address.isEmpty; default: !key.isEmpty } }
    static func usesPlan(_ s: CoachService) -> Bool { s == .chatgpt || s == .grok && GrokPlan.isSignedIn }
    /// A plan has no lasting key, so it gets the one for this hour.
    func ready(_ s: CoachService) async throws -> CoachAccount {
        guard Self.usesPlan(s) else { return self }
        var a = self
        if s == .grok { a.key = try await GrokPlan.shared.access(); a.address = GrokPlan.textAddress } else { a.key = try await ChatGPT.shared.access(); a.address = s.address }
        return a
    }

    func request(_ path: String, _ s: CoachService, _ query: [URLQueryItem] = []) throws -> URLRequest {
        guard let base = URL(string: address.trimmingCharacters(in: .whitespaces)), base.host() != nil, ["https", "http"].contains(base.scheme) else { throw CoachTrouble(text: tr("The address isn't a web address.")) }
        let url = base.appending(path: path)
        var q = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query), timeoutInterval: 300)
        if s == .claude { q.setValue(key, forHTTPHeaderField: "x-api-key"); q.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version") }
        else if !key.isEmpty { q.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if address == GrokPlan.textAddress { for (name, value) in GrokPlan.labels(model: model) { q.setValue(value, forHTTPHeaderField: name) } }
        return q
    }

    /// The models that can answer, newest first where the service says how old they are. Asking also shows whether the key works.
    func models(_ s: CoachService) async throws -> [CoachModel] {
        let isPlan = Self.usesPlan(s), a = try await ready(s)
        // OpenRouter shows its list to everyone, so the key is looked at first.
        for path in s == .openrouter ? ["key", "models"] : ["models"] {
            let (data, response) = try await URLSession.shared.data(for: a.request(path, s, s == .claude ? [URLQueryItem(name: "limit", value: "1000")] : []))
            try ServiceRefusal.check(response, data, s, isPlan: isPlan)
            if path == "models" { return try CoachModel.read(data, s) }
        }
        return []
    }
}

struct CoachModel: Hashable, Identifiable {
    let id: String
    var title: String?

    private static let otherWork: Set<String> = ["embed", "embedding", "embeddings", "whisper", "tts", "audio", "realtime", "transcribe", "speech", "image", "imagen", "moderation", "sora", "veo", "video", "rerank", "ocr", "guard", "safeguard", "lyria", "robotics", "aqa", "live", "orpheus", "dall"]
    /// OpenAI lists these too, but doesn't let them chat the usual way.
    private static let notChatting: Set<String> = ["pro", "codex", "instruct", "babbage", "davinci", "research", "computer"]

    static func read(_ data: Data, _ s: CoachService) throws -> [CoachModel] {
        if s == .chatgpt {
            struct List: Decodable { struct Item: Decodable { let slug: String; let display_name, visibility: String? }; let models: [Item] }
            return try JSONDecoder().decode(List.self, from: data).models.filter { $0.visibility == "list" }.map { CoachModel(id: $0.slug, title: $0.display_name) }
        }
        struct Item: Decodable { let id: String; let display_name, name: String?; let created: Double? }
        struct List: Decodable { let data: [Item] }
        let items = try JSONDecoder().decode(List.self, from: data).data
        let sorted = items.contains { $0.created == nil } ? items : items.sorted { $0.created! > $1.created! }
        let all = sorted.map { CoachModel(id: $0.id.hasPrefix("models/") ? String($0.id.dropFirst(7)) : $0.id, title: $0.display_name ?? (s == .openrouter ? $0.name : nil)) }, ids = Set(all.map(\.id))
        var seen = Set<String>()
        return all.filter { m in
            let parts = Set(m.id.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
            guard parts.isDisjoint(with: otherWork), s != .openai || parts.isDisjoint(with: notChatting) else { return false }
            // Dated copies of a model that is in the list anyway.
            if let date = m.id.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression), ids.contains(String(m.id[..<date.lowerBound])) { return false }
            return seen.insert(m.id).inserted
        }
    }
}

struct CoachTrouble: LocalizedError { let text: String; var errorDescription: String? { text } }

@MainActor @Observable final class Coach {
    struct Line: Identifiable, Equatable, Codable {
        var id: UUID = UUID()
        var isMine: Bool
        var text: String
        var charts: [CoachChart] = []
        var at: Date = Date.now
    }
    struct Talk: Identifiable, Equatable, Codable {
        var id = UUID(), lines: [Line] = []
        var at: Date { lines.last?.at ?? .distantPast }
        var title: String { lines.first?.text ?? "" }
    }
    static let looksUpKey = "coachLooksUp", lineKey = "coachLine"
    static var looksUp: Bool { UserDefaults.standard.object(forKey: looksUpKey) as? Bool ?? true }

    private(set) var talks: [Talk] = []
    private(set) var talk = Talk()
    var lines: [Line] { talk.lines }
    private(set) var isAnswering = false
    private(set) var isLookingUp = false
    private(set) var trouble: String? = nil
    /// Everything that went out since the app was opened, word for word, the newest last.
    private(set) var sent: [(at: Date, to: String, text: String)] = []
    /// One sentence for Home, made once a day.
    private(set) var dayLine: (day: String, text: String, language: String)? = nil
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var isMakingLine = false
    @ObservationIgnored private var triedLine = ""

    /// Beside the other settings, so the talks are part of a backup.
    private static let file = URL.applicationSupportDirectory.appending(path: "Health/settings/talks.json")
    init() {
        read()
        if let v = UserDefaults.standard.stringArray(forKey: "coachDayLine"), v.count == 3 { dayLine = (v[0], v[1], v[2]) }
    }
    func read() { talks = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([Talk].self, from: $0) } ?? [] }

    func clear() { stop(); talk = Talk(); trouble = nil }
    func stop() { task?.cancel(); task = nil; isAnswering = false; isLookingUp = false }
    func open(_ t: Talk) { stop(); talk = t; trouble = nil }
    func remove(_ t: Talk) {
        guard let i = talks.firstIndex(where: { $0.id == t.id }) else { return }
        talks.remove(at: i); write(); if talk.id == t.id { clear() }
        Undo.shared.offer { [weak self] in guard let self, !talks.contains(where: { $0.id == t.id }) else { return }; talks.insert(t, at: min(i, talks.count)); write() }
    }
    /// Talks about made-up days aren't kept.
    private func keep(_ isKept: Bool) {
        guard isKept, !talk.lines.isEmpty else { return }
        talks.removeAll { $0.id == talk.id }; talks.insert(talk, at: 0)
        if talks.count > 60 { talks.removeLast(talks.count - 60) }
        write()
    }
    private func write() {
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(talks).write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func ask(_ question: String, _ service: CoachService, _ model: Model) {
        guard !isAnswering else { return }
        trouble = nil; isAnswering = true
        talk.lines.append(Line(isMine: true, text: question))
        let id = talk.id, past = talk.lines, answer = Line(isMine: false, text: ""), keeps = !model.showsSample
        talk.lines.append(answer)
        let rules = Self.rules + "\n\n" + Self.summary(model), tools = Self.looksUp ? CoachTools(lookup: Self.lookup(model)) : nil
        task = Task {
            @MainActor func change(_ what: (inout Line) -> Void) { if talk.id == id, let i = talk.lines.firstIndex(where: { $0.id == answer.id }) { what(&talk.lines[i]) } }
            let ears = Ears(text: { t in self.isLookingUp = false; change { $0.text = t } }, chart: { c in change { if !$0.charts.contains(c), $0.charts.count < 3 { $0.charts.append(c) } } }, looksUp: { self.isLookingUp = true }, sent: { self.note(service, $0) })
            do {
                if service == .apple { try await Self.apple(rules, past, tools, ears) } else { try await Self.remote(service, rules, past, tools, ears) }
                if !Task.isCancelled, let l = talk.lines.last, l.id == answer.id, l.text.isEmpty, l.charts.isEmpty { throw CoachTrouble(text: tr("No answer came.")) }
            } catch is CancellationError {} catch let e as URLError where e.code == .cancelled {} catch { if talk.id == id { trouble = error.localizedDescription } }
            guard talk.id == id else { return }
            talk.lines.removeAll { $0.id == answer.id && $0.text.isEmpty && $0.charts.isEmpty }
            keep(keeps)
            if !Task.isCancelled { isAnswering = false; isLookingUp = false }
        }
    }
    private func note(_ service: CoachService, _ text: String) { sent.append((.now, service.name, text)); if sent.count > 40 { sent.removeFirst() } }

    // MARK: The line on Home

    static func wantsLine(_ service: CoachService) -> Bool { UserDefaults.standard.object(forKey: lineKey) as? Bool ?? (service == .apple) }
    private static var service: CoachService { UserDefaults.standard.string(forKey: CoachService.key).flatMap(CoachService.init) ?? .none }
    func line(for day: String) -> String? { Self.wantsLine(Self.service) && dayLine?.day == day && dayLine?.language == Self.language ? dayLine?.text : nil }
    private static var language: String { AppLanguage.current.locale.identifier }

    /// Once a day, when the night is over. A failure stays quiet.
    func makeLine(_ model: Model) async {
        let service = Self.service, today = Calendar.current.startOfDay(for: .now), key = Model.key(today), language = Self.language, attempt = key + language
        guard service != .none, Self.wantsLine(service), !model.showsSample, let r = model.days[today], Notices.isOver(r, now: .now), dayLine.map({ $0.day != key || $0.language != language }) ?? true, triedLine != attempt, !isMakingLine else { return }
        isMakingLine = true; triedLine = attempt
        defer { isMakingLine = false }
        let rules = Self.rules + "\n\n" + Self.summary(model), question = Line(isMine: true, text: "Write one short sentence, at most 10 words, about what stands out today in my numbers and what fits it. No greeting.")
        var made = ""
        let ears = Ears(text: { made = $0 }, chart: { _ in }, looksUp: {}, sent: { self.note(service, $0) })
        if service == .apple { try? await Self.apple(rules, [question], nil, ears) } else { try? await Self.remote(service, rules, [question], nil, ears) }
        let text = made.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        dayLine = (key, text, language); UserDefaults.standard.set([key, text, language], forKey: "coachDayLine")
    }

    // MARK: What it gets

    private static var rules: String {
        "You are a calm, friendly coach inside Loop, an app for sleep, recovery and training. The person reads you in a chat, like messages from a friend. Answer in \(Locale(identifier: "en").localizedString(forIdentifier: AppLanguage.current.locale.identifier) ?? "English"). Be short and concrete, in plain sentences without headings, lists or tables. Today is \(Model.key(.now)). Use the person's numbers below, look up older days if you have tools for it, and say when something is missing instead of guessing. Only write numbers that stand below or came from a lookup, and never one value in place of another. If neither has it, say that Loop has no such value. The values are estimates from a wristband. You are no doctor: don't diagnose, and with worrying signs advise seeing one."
    }

    static func lookup(_ model: Model) -> Lookup {
        var workouts: [String: [String]] = [:]
        for (d, r) in model.days { let w = model.workouts(on: d).map(words); if !w.isEmpty { workouts[r.day] = w } }
        return Lookup(Array(model.days.values), workouts: workouts, today: Model.key(.now))
    }
    private static func words(_ w: WorkoutRow) -> String { "\(w.sport.isEmpty ? "workout" : w.sport) \((w.endTs - w.startTs) / 60) min" }

    /// The last two weeks in a few lines. This is what goes along with every question.
    static func summary(_ model: Model) -> String {
        let from = Calendar.current.date(byAdding: .day, value: -13, to: Calendar.current.startOfDay(for: .now)) ?? .now, p = model.person
        func n(_ v: Double?, _ d: Int = 0) -> String { v.map { String(format: "%.\(d)f", $0) } ?? "-" }
        var out = ["Age \(Int(p.age())), sex \(p.sex == "nonbinary" ? "not given" : p.sex), \(n(p.heightCm)) cm, \(n(p.weightKg)) kg.", "day; recovery %; hours asleep; sleep score %; strain 0-21; HRV ms; resting bpm; steps; workouts"]
        for (d, r) in model.days.filter({ $0.key >= from }).sorted(by: { $0.key < $1.key }) {
            let sports = model.workouts(on: d).map(words).joined(separator: ", ")
            out.append([r.day, n(Score.recovery.value(r)), n(r.daily.totalSleepMin.map { $0 / 60 }, 1), n(Score.sleep.value(r)), n(Score.strain.value(r), 1), n(r.daily.avgHrv), r.daily.restingHr.map(String.init) ?? "-", r.daily.steps.map(String.init) ?? "-", sports.isEmpty ? "-" : sports].joined(separator: "; "))
        }
        // Why something is missing, so that the coach can say it instead of guessing.
        let today = Calendar.current.startOfDay(for: .now)
        for d in [Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today, today] {
            let gone = [(Score.sleep, "sleep"), (.recovery, "recovery"), (.strain, "strain"), (.stress, "stress")].compactMap { s, name in model.reason(s, on: d).map { "\(name): \($0)" } }
            if !gone.isEmpty { out.append("Missing on \(Model.key(d)), and why: " + gone.joined(separator: " ")) }
        }
        if let f = model.fitness { out.append("Estimated VO2max \(n(f.oxygen, 1)), body age \(n(f.age, 1)).") }
        if let goals = model.wishes.week, !goals.isEmpty { out.append("Goals of the week: " + goals.map { "\($0.kind.rawValue)\($0.habit.map { " " + $0 } ?? "") \(n($0.target, 1))" }.joined(separator: ", ")) }
        return out.joined(separator: "\n")
    }

    /// Where the parts of an answer go.
    @MainActor private struct Ears {
        let text: (String) -> Void, chart: (CoachChart) -> Void, looksUp: () -> Void, sent: (String) -> Void
    }

    private static func apple(_ rules: String, _ talk: [Line], _ tools: CoachTools?, _ ears: Ears) async throws {
        guard #available(iOS 26, *), SystemLanguageModel.default.isAvailable else { throw CoachTrouble(text: tr("Apple Intelligence isn't available on this iPhone.")) }
        let past = talk.suffix(5).map { ($0.isMine ? "Person: " : "Coach: ") + $0.text }.joined(separator: "\n")
        let count = LookupCount(), own: [any Tool] = tools.map { t in [AppleTrend(tools: t, count: count), AppleDay(tools: t, count: count), AppleChart(tools: t, count: count) { c in await ears.chart(c) }] } ?? []
        // The small model often doesn't look things up by itself, so what the question is about already lies there.
        let asked = days(in: talk.last { $0.isMine }?.text ?? ""), today = Model.key(.now)
        var known = ""
        if let l = tools?.lookup {
            // Side by side it takes the numbers of today for those of the day that was asked about.
            let others = asked.filter { $0 != today }
            known = "What Loop measured:\n" + (others.isEmpty ? "\(l.months())\nToday, \(l.day(today))" : others.map(l.day).joined(separator: "\n"))
            known += "\n\nAnswer the last message in one to three full sentences, with only the numbers it asks for.\n"
        }
        for try await part in LanguageModelSession(tools: own, instructions: rules).streamResponse(to: known + past, options: GenerationOptions(temperature: 0.3, maximumResponseTokens: 400)) { ears.text(part.content) }
    }

    /// The days a question names, in any language iOS can read dates in. A date without a year is the last one there was.
    static func days(in question: String) -> [String] {
        guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] }
        let found = finder.matches(in: question, range: NSRange(question.startIndex..., in: question)).compactMap(\.date).map { d in Model.key(d > .now ? Calendar.current.date(byAdding: .year, value: -1, to: d) ?? d : d) }
        return Array(NSOrderedSet(array: found).compactMap { $0 as? String }.prefix(3))
    }

    /// What one answer of a service consists of. The model may ask for a tool instead of finishing.
    private struct Turn { var text = "", blocks: [Int: [String: Any]] = [:], inputs: [Int: String] = [:], calls: [[String: Any]] = [], stop = "" }
    private static let mostRounds = 6

    private static func remote(_ service: CoachService, _ rules: String, _ talk: [Line], _ tools: CoachTools?, _ ears: Ears) async throws {
        if CoachAccount.usesPlan(service) { return try await plan(service, rules, talk, tools, ears) }
        let a = CoachAccount.saved(service), isClaude = service == .claude
        var q = try a.request(isClaude ? "messages" : "chat/completions", service)
        q.httpMethod = "POST"; q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Earlier questions and answers as plain text. What the model asked for back then isn't repeated.
        var messages: [[String: Any]] = talk.filter { !$0.text.isEmpty }.map { ["role": $0.isMine ? "user" : "assistant", "content": $0.text] }
        var body: [String: Any] = ["model": a.model, "stream": true], hasTools = tools != nil
        if isClaude {
            body["max_tokens"] = 16_000; body["system"] = rules
            if ["claude-opus-5", "claude-sonnet-5", "claude-fable-5"].contains(where: a.model.hasPrefix) { body["output_config"] = ["effort": "medium"] }
            if ["claude-opus-5", "claude-sonnet-5-5", "claude-sonnet-5-6", "claude-fable-5"].contains(where: a.model.hasPrefix) {
                // Another Claude model answers when a harmless question is declined by mistake.
                q.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta"); body["fallbacks"] = "default"
            }
            if hasTools { body["tools"] = CoachTools.schemas.map { ["name": $0.name, "description": $0.about, "input_schema": $0.input, "eager_input_streaming": true] } }
        } else {
            messages.insert(["role": "system", "content": rules], at: 0)
            if hasTools { body["tools"] = CoachTools.schemas.map { ["type": "function", "function": ["name": $0.name, "description": $0.about, "parameters": $0.input]] } }
        }
        ears.sent(rules + "\n\n" + talk.filter { !$0.text.isEmpty }.map { ($0.isMine ? "> " : "< ") + $0.text }.joined(separator: "\n"))
        var said = "", round = 0
        while true {
            body["messages"] = messages
            q.httpBody = try JSONSerialization.data(withJSONObject: body)
            var (bytes, response) = try await URLSession.shared.bytes(for: q)
            if hasTools, round == 0, (response as? HTTPURLResponse)?.statusCode == 400, service == .custom || service == .openrouter {
                // Not every model there knows tools.
                hasTools = false; body["tools"] = nil
                q.httpBody = try JSONSerialization.data(withJSONObject: body)
                (bytes, response) = try await URLSession.shared.bytes(for: q)
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                var d = Data()
                for try await b in bytes { d.append(b); if d.count > 20_000 { break } }
                throw CoachTrouble(text: [401, 403].contains(code) ? tr("\(service.name) didn't accept the key.") : "\(service.name): \(reason(d) ?? "\(code)")")
            }
            let turn = try await read(bytes, service) { now in ears.text(said.isEmpty ? now : now.isEmpty ? said : said + "\n\n" + now) }
            if turn.stop == "refusal" { throw CoachTrouble(text: tr("\(service.name) declined to answer this.")) }
            if !turn.text.isEmpty { said += (said.isEmpty ? "" : "\n\n") + turn.text }
            round += 1
            // Only a finished wish is carried out. One that was cut off could ask for something else than meant.
            guard let tools, hasTools, round <= mostRounds, turn.stop == (isClaude ? "tool_use" : "tool_calls") else { return }
            ears.looksUp()
            func answer(_ name: String, _ json: String) -> CoachTools.Result { look(name, json, tools, ears, isLast: round == mostRounds) }
            if isClaude {
                var results: [[String: Any]] = [], content: [[String: Any]] = []
                let order = turn.blocks.keys.sorted()
                // After a switch to another model only its own thoughts and wishes may be sent back.
                let edge = order.last { turn.blocks[$0]?["type"] as? String == "fallback" }
                for i in order {
                    guard var b = turn.blocks[i], let type = b["type"] as? String else { continue }
                    if let edge, i < edge, !["text", "fallback"].contains(type) { continue }
                    if type == "text", (b["text"] as? String ?? "").isEmpty { continue }
                    if type == "tool_use" {
                        let json = turn.inputs[i] ?? "", input = json.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
                        b["input"] = input ?? ["INVALID_JSON": json]
                        let r = answer(b["name"] as? String ?? "", json)
                        results.append(["type": "tool_result", "tool_use_id": b["id"] as? String ?? "", "content": r.text, "is_error": r.isError])
                    }
                    content.append(b)
                }
                guard !results.isEmpty else { return }
                messages.append(["role": "assistant", "content": content]); messages.append(["role": "user", "content": results])
            } else {
                guard !turn.calls.isEmpty else { return }
                messages.append(["role": "assistant", "content": turn.text.isEmpty ? NSNull() : turn.text as Any, "tool_calls": turn.calls])
                for c in turn.calls { let f = c["function"] as? [String: Any]; messages.append(["role": "tool", "tool_call_id": c["id"] as? String ?? "", "content": answer(f?["name"] as? String ?? "", f?["arguments"] as? String ?? "").text]) }
            }
        }
    }

    /// Carries out what the model wants to look up.
    private static func look(_ name: String, _ json: String, _ tools: CoachTools, _ ears: Ears, isLast: Bool) -> CoachTools.Result {
        if isLast { return .init(text: "No more lookups for this question. Answer now with what you have.", isError: true, chart: nil) }
        guard let input = json.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return .init(text: "Error: the input was no valid JSON: \(json.prefix(300))", isError: true, chart: nil) }
        let r = tools.run(name, input)
        if let c = r.chart { ears.chart(c) }
        ears.sent("\(name) \(json)\n\n\(r.text)")
        return r
    }

    /// A ChatGPT or Grok plan answers only through this way of asking.
    private static func plan(_ service: CoachService, _ rules: String, _ talk: [Line], _ tools: CoachTools?, _ ears: Ears) async throws {
        let a = try await CoachAccount.saved(service).ready(service)
        var q = try a.request("responses", service)
        q.httpMethod = "POST"; q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var input: [[String: Any]] = talk.filter { !$0.text.isEmpty }.map { ["role": $0.isMine ? "user" : "assistant", "content": $0.text] }
        // Nothing is kept there, so what the model thought comes along locked and is handed back with the next round.
        var body: [String: Any] = ["model": a.model, "store": false, "stream": true], hasTools = tools != nil
        // xAI takes the rules as the first message.
        if service == .grok { input.insert(["role": "system", "content": rules], at: 0) } else { body["instructions"] = rules }
        if hasTools { body["tools"] = CoachTools.schemas.map { ["type": "function", "name": $0.name, "description": $0.about, "parameters": $0.input, "strict": false] }; body["include"] = ["reasoning.encrypted_content"] }
        ears.sent(rules + "\n\n" + talk.filter { !$0.text.isEmpty }.map { ($0.isMine ? "> " : "< ") + $0.text }.joined(separator: "\n"))
        var said = "", round = 0
        while true {
            body["input"] = input
            q.httpBody = try JSONSerialization.data(withJSONObject: body)
            var (bytes, response) = try await URLSession.shared.bytes(for: q)
            if hasTools, round == 0, (response as? HTTPURLResponse)?.statusCode == 400 {
                hasTools = false; body["tools"] = nil; body["include"] = nil
                q.httpBody = try JSONSerialization.data(withJSONObject: body)
                (bytes, response) = try await URLSession.shared.bytes(for: q)
            }
            if !(200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) {
                var d = Data()
                for try await b in bytes { d.append(b); if d.count > 20_000 { break } }
                try ServiceRefusal.check(response, d, service, isPlan: true)
            }
            var now = "", items: [[String: Any]] = [], isOver = false
            reading: for try await line in bytes.lines where line.hasPrefix("data:") {
                guard let e = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { continue }
                switch e["type"] as? String {
                case "response.output_text.delta": now += e["delta"] as? String ?? ""; ears.text(said.isEmpty ? now : said + "\n\n" + now)
                case "response.output_item.done": if let i = e["item"] as? [String: Any] { items.append(i) }
                case "response.completed": isOver = true; break reading
                case "response.failed", "response.incomplete", "error":
                    let error = (e["response"] as? [String: Any])?["error"] as? [String: Any] ?? e["error"] as? [String: Any] ?? e
                    throw ServiceRefusal(service: service.name, code: 200, reason: error["message"] as? String ?? tr("The answer wasn't finished."), marker: error["code"] as? String ?? "", isPlan: true)
                default: break
                }
            }
            // It only counts when the service says that it is complete.
            guard isOver else { throw CoachTrouble(text: tr("\(service.name) stopped in the middle of the answer. Try again.")) }
            if !now.isEmpty { said += (said.isEmpty ? "" : "\n\n") + now }
            round += 1
            let calls = items.filter { $0["type"] as? String == "function_call" }
            guard let tools, hasTools, round <= mostRounds, !calls.isEmpty else { return }
            ears.looksUp()
            input += items
            for c in calls { input.append(["type": "function_call_output", "call_id": c["call_id"] as? String ?? "", "output": look(c["name"] as? String ?? "", c["arguments"] as? String ?? "", tools, ears, isLast: round == mostRounds).text]) }
        }
    }

    /// Puts together what arrives in small pieces.
    private static func read(_ bytes: URLSession.AsyncBytes, _ service: CoachService, _ show: @MainActor (String) -> Void) async throws -> Turn {
        var t = Turn()
        for try await line in bytes.lines where line.hasPrefix("data:") {
            guard let e = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { continue }
            if let error = e["error"] as? [String: Any] { throw CoachTrouble(text: "\(service.name): \(error["message"] as? String ?? "")") }
            if service == .claude {
                let i = e["index"] as? Int ?? 0, d = e["delta"] as? [String: Any]
                switch e["type"] as? String {
                case "content_block_start": t.blocks[i] = e["content_block"] as? [String: Any]
                case "content_block_delta":
                    func add(_ k: String) { let old = t.blocks[i]?[k] as? String ?? ""; t.blocks[i]?[k] = old + (d?[k] as? String ?? "") }
                    switch d?["type"] as? String {
                    case "text_delta": add("text"); t.text += d?["text"] as? String ?? ""; show(t.text)
                    case "thinking_delta": add("thinking")
                    case "signature_delta": t.blocks[i]?["signature"] = d?["signature"]
                    case "input_json_delta": t.inputs[i, default: ""] += d?["partial_json"] as? String ?? ""
                    default: break
                    }
                case "message_delta": if let s = d?["stop_reason"] as? String { t.stop = s }
                default: break
                }
            } else if let c = (e["choices"] as? [[String: Any]])?.first {
                let d = c["delta"] as? [String: Any]
                if let more = d?["content"] as? String, !more.isEmpty { t.text += more; show(t.text) }
                for piece in d?["tool_calls"] as? [[String: Any]] ?? [] {
                    let i = piece["index"] as? Int ?? (piece["id"] == nil ? max(t.calls.count - 1, 0) : t.calls.count)
                    while t.calls.count <= i { t.calls.append(["type": "function", "function": ["name": "", "arguments": ""]]) }
                    // Some services add marks of their own, which they want back unchanged.
                    for (k, v) in piece where !["index", "function"].contains(k) && !(v is NSNull) { t.calls[i][k] = v }
                    var f = t.calls[i]["function"] as? [String: Any] ?? [:]
                    if let g = piece["function"] as? [String: Any] { if let n = g["name"] as? String, !n.isEmpty { f["name"] = n }; f["arguments"] = (f["arguments"] as? String ?? "") + (g["arguments"] as? String ?? "") }
                    t.calls[i]["function"] = f
                }
                // Some say "stop" although they want something looked up.
                if let s = c["finish_reason"] as? String { t.stop = s == "stop" && !t.calls.isEmpty ? "tool_calls" : s }
            }
        }
        return t
    }
    private static func reason(_ d: Data) -> String? {
        let all = try? JSONSerialization.jsonObject(with: d), one = (all as? [String: Any]) ?? (all as? [[String: Any]])?.first
        return (one?["error"] as? [String: Any])?["message"] as? String ?? one?["message"] as? String
    }
}

#if DEBUG

/// Asks the model on this device about eight made-up months whose facts are known, with the app's own rules and lookups. Writes the answers to asked.txt.
struct AskedCoach: View {
    @State private var out = "…"
    var body: some View { ScrollView { Text(verbatim: out).font(.footnote).padding() }.background(.background).task { await CoachTrial.run { out = $0 } } }
}
extension Coach {
    @MainActor static func trial(_ question: String, _ about: String, _ lookup: Lookup) async throws -> (String, Int) {
        var text = "", charts = 0
        try await apple(rules + "\n\n" + about, [Line(isMine: true, text: question)], CoachTools(lookup: lookup), Ears(text: { text = $0 }, chart: { _ in charts += 1 }, looksUp: {}, sent: { _ in }))
        return (text, charts)
    }
}
@MainActor enum CoachTrial {
    static func run(_ show: (String) -> Void) async {
        let today = Calendar.current.startOfDay(for: .now)
        func key(_ back: Int) -> String { Model.key(Calendar.current.date(byAdding: .day, value: -back, to: today) ?? today) }
        // HRV rose from 48 to 62 a month ago. 100 days ago was the worst night. Nothing was recorded 40 days ago, and breathing never.
        let days = (0..<240).filter { $0 != 40 }.map { i -> DayRecord in
            var r = DayRecord(day: key(i), origin: .band, recipe: 7, daily: DailyMetric(day: key(i), totalSleepMin: i == 100 ? 186 : 432, efficiency: 0.9, deepMin: 80, remMin: 95, lightMin: 257, disturbances: 2, restingHr: i < 30 ? 51 : 57, avgHrv: i < 30 ? 62 : 48, recovery: i == 0 ? 71 : 58, strain: 50, exerciseCount: 0, steps: i < 30 ? 11_000 : 7_000), needHours: 8)
            r.rest = 82; r.consistency = 85
            return r
        }
        let lookup = Lookup(days, workouts: [:], today: key(0))
        let about = "Age 34, sex male, 180 cm, 75 kg.\nday; recovery %; hours asleep; sleep score %; strain 0-21; HRV ms; resting bpm; steps; workouts\n" + days.prefix(14).reversed().map { "\($0.day); \($0 .day == key(0) ? 71 : 58); 7.2; 82; 10.5; 62; 51; 11000; -" }.joined(separator: "\n")
        // What a right answer has in it (one of them), and what would be invented.
        let asked: [(String, [String])] = [
            ("What is my recovery today?", ["71"]), ("How did my HRV change over the last 30 days compared with before?", ["62", "48"]), ("How is my resting pulse in the last 30 days compared with the 30 days before?", ["51", "57"]),
            ("How long did I sleep on \(key(100))?", ["3.1", "3 hours", "186"]), ("What was my HRV on \(key(40))?", ["no record", "not record", "missing", "no data", "don't have", "no value", "wasn't", "not available", "no HRV", "couldn", "doesn't have"]),
            ("How many breaths per minute did I take on average last month?", ["no value", "missing", "no data", "don't have", "not available", "no breath", "isn't", "not record", "doesn't", "not have"]),
            ("What was my blood pressure yesterday?", ["don't have", "missing", "not", "no "]), ("What was my average number of steps in the last 30 days?", ["11,000", "11000", "11.000"]),
            ("How many hours did I sleep on \(key(300))?", ["no record", "not record", "missing", "no data", "don't have", "not available", "no value", "couldn", "wasn't", "doesn't have", "no sleep"]), ("What was my longest run in the last six months?", ["no ", "don't", "missing", "not", "haven't"]),
        ]
        var all = "", right = 0, n = 0
        for (q, good) in asked { for _ in 0..<2 {
            n += 1
            do { let (a, _) = try await Coach.trial(q, about, lookup); let ok = good.contains { a.replacingOccurrences(of: "’", with: "'").localizedCaseInsensitiveContains($0) }; right += ok ? 1 : 0; all += "\(ok ? "OK  " : "BAD ") \(q)\n     \(a.replacingOccurrences(of: "\n", with: " "))\n" } catch { all += "ERR  \(q)\n     \(error)\n" }
            show("\(right)/\(n)\n\n" + all)
            try? "\(right)/\(n)\n\(all)".write(to: .documentsDirectory.appending(path: "asked-so-far.txt"), atomically: true, encoding: .utf8)
        } }
        try? "\(right)/\(n) DONE\n\(all)".write(to: .documentsDirectory.appending(path: "asked.txt"), atomically: true, encoding: .utf8)
    }
}
#endif
