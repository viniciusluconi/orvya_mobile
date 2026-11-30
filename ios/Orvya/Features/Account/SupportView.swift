import Observation
import OrvyaKit
import SwiftUI

/// Suporte: central de ajuda, atalhos "Comece por aqui", vídeos e, com `features.supportChat`, o chat de suporte.
struct SupportView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var settings: LoadState<PublicSettings> = .idle
    @State private var page: AccountWebPage?

    init() {}

    private static let guides: [(title: String, tip: String, module: String, icon: String)] = [
        ("Processos", "Andamentos, prazos e audiências.", "matters", "briefcase"),
        ("Agenda", "Tarefas e compromissos da equipe.", "agenda", "calendar"),
        ("Contatos", "Clientes, partes e atendimentos.", "contacts", "person.2"),
        ("Documentos", "Modelos e arquivos.", "documents", "doc.on.doc"),
    ]

    var body: some View {
        let me = session.me
        let firstName = SupportChatRules.callName(name: me?.user.name ?? "", nickname: me?.user.nickname)
        List {
            Group {
                Section {
                    Text("Olá, \(firstName)! Como podemos ajudar?")
                        .font(.orvya(.headline))
                        .accessibilityAddTraits(.isHeader)
                }
                if me?.flag("supportChat") == true {
                    Section {
                        NavigationLink { SupportChatView() } label: {
                            Label("Conversar com o suporte", systemImage: "bubble.left.and.bubble.right")
                        }
                        .accessibilityIdentifier("support.chat")
                    } footer: {
                        Text("Atendimento pela equipe do Orvya, com o assistente virtual identificado como IA.")
                    }
                }
                Section {
                    Button {
                        if let url = URL(string: "https://orvya.net/ajuda") { page = AccountWebPage(url: url) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Central de ajuda", systemImage: "book")
                            Text("Guias passo a passo e soluções para problemas comuns.").font(.orvya(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("support.helpCenter")
                    Button {
                        if let url = URL(string: "mailto:\(SupportChatRules.supportEmail)") { openURL(url) }
                    } label: {
                        Label("E-mail: \(SupportChatRules.supportEmail)", systemImage: "envelope")
                    }
                }
                Section("Comece por aqui") {
                    ForEach(Self.guides, id: \.module) { g in
                        NavigationLink(value: AppRoute.module(g.module)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(g.title, systemImage: g.icon)
                                Text(g.tip).font(.orvya(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Aprenda mais sobre o Orvya") {
                    switch settings {
                    case .idle, .loading:
                        ProgressView()
                    case let .failed(error):
                        ErrorStateView(error: error) { await load() }
                    case let .loaded(s):
                        if s.videos.isEmpty {
                            Text("Nenhum vídeo publicado ainda.").foregroundStyle(.secondary)
                        }
                        ForEach(s.videos, id: \.url) { v in
                            Button {
                                if let url = URL(string: v.url) { page = AccountWebPage(url: url) }
                            } label: {
                                HStack(spacing: 12) {
                                    AsyncImage(url: v.thumbnail.flatMap(URL.init(string:))) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Image(systemName: "play.rectangle.fill").font(.orvya(.title2)).foregroundStyle(Color.brandPrimary)
                                    }
                                    .frame(width: 80, height: 45)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .accessibilityHidden(true)
                                    Text(v.title).foregroundStyle(Color.orvyaInk).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Suporte")
        .navigationBarTitleDisplayMode(.inline)
        .accountSafariSheet($page)
        .refreshable { await load() }
        .task { if settings.value == nil { settings = .loading; await load() } }
        .accessibilityIdentifier("account.lista")
    }

    private func load() async {
        settings = await accountFetch(settings) { try await AccountProfileService(client: session.client).publicSettings() }
    }
}

// MARK: - Chat de suporte

/// Estado do chat: conversa guiada (saudação → telefone → mensagem) sem atendimento aberto; depois, a conversa, com
/// consulta a cada 4 s enquanto a tela está aberta (sem SSE, como o web).
@MainActor
@Observable
final class AccountSupportChatModel {
    enum Phase: Equatable { case loading, failed(String), off, guided, talk }

    var phase: Phase = .loading
    var status: SupportChatStatus?
    var messages: [SupportChatMessage] = []
    var pending: String?
    var serverTyping = false
    var waitUntil: Date?
    var closed = false
    var received: String?
    /// Telefone escolhido na conversa guiada (antes da mensagem).
    var phone: String?
    var introPhone: String?

    private var seq = 0
    private var sent: [Date] = []
    private var failures = 0
    private let service: SupportChatService

    init(client: APIClient) {
        service = SupportChatService(client: client)
    }

    var typing: Bool { serverTyping || (waitUntil.map { $0 > Date() } ?? false) }

    func load() async {
        phase = .loading
        do {
            let s = try await service.status()
            status = s
            phase = !s.enabled ? .off : s.open ? .talk : .guided
        } catch let e as APIError where e.code == "CHAT_DISABLED" {
            phase = .off
        } catch APIError.cancelled {
        } catch {
            phase = .failed((error as? APIError)?.userMessage ?? APIError.genericMessage)
        }
    }

    /// Uma consulta; devolve a espera até a próxima (ou `nil` para parar).
    func pollOnce() async -> TimeInterval? {
        do {
            let r = try await service.messages(after: seq)
            failures = 0
            status?.online = r.online == true
            closed = r.closed
            serverTyping = r.typing == true
            absorb(r.messages)
            return SupportChatRules.pollOpen
        } catch let e as APIError {
            if e.code == "CHAT_NOT_FOUND" { restart(); return nil }
            if e.code == "CHAT_DISABLED" { phase = .off; return nil }
            if e == .cancelled { return SupportChatRules.pollOpen }
            failures += 1
            return min(60, 10 * Double(failures))
        } catch {
            failures += 1
            return min(60, 10 * Double(failures))
        }
    }

    func poll() async {
        while !Task.isCancelled, phase == .talk {
            guard let wait = await pollOnce() else { return }
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    private func absorb(_ incoming: [SupportChatMessage]) {
        guard !incoming.isEmpty else { return }
        let fresh = incoming.filter { $0.seq > seq }
        seq = max(seq, incoming.map(\.seq).max() ?? seq)
        messages = SupportChatRules.merge(messages, incoming)
        if fresh.contains(where: { !$0.isMine }) {
            waitUntil = nil
            received = nil
        }
    }

    private func restart() {
        seq = 0
        messages = []
        received = nil
        serverTyping = false
        waitUntil = nil
        closed = false
        phone = nil
        introPhone = nil
        status?.open = false
        phase = .guided
    }

    func check(_ raw: String) -> String? {
        SupportChatRules.textError(raw) ?? SupportChatRules.sendGate(history: sent)
    }

    /// Começa o atendimento: devolve o erro (campo e mensagem) ou `nil`.
    func start(message raw: String) async -> (field: String?, message: String)? {
        guard let phone else { return ("phone", "Informe o telefone.") }
        if let problem = check(raw) { return ("message", problem) }
        if status?.preview == true { return ("message", SupportChatRules.previewNotice) }
        let text = SupportChatRules.cleanText(raw)
        sent.append(Date())
        pending = text
        defer { pending = nil }
        do {
            let r = try await service.start(phone: phone, message: text)
            seq = 0
            messages = []
            introPhone = phone
            closed = r.closed
            status?.online = r.online == true
            status?.open = true
            absorb(r.messages)
            if status?.assistant == true {
                waitUntil = Date().addingTimeInterval(SupportChatRules.assistantWait)
            } else if !r.messages.contains(where: { !$0.isMine }) {
                received = SupportChatRules.receivedNotice(status)
            }
            phase = .talk
            return nil
        } catch let e as APIError {
            if e.code == "CHAT_DISABLED" { phase = .off; return nil }
            if let m = e.fieldMessages["phone"] { return ("phone", m) }
            if let m = e.fieldMessages["message"] { return ("message", m) }
            return (nil, e.userMessage)
        } catch {
            return (nil, APIError.genericMessage)
        }
    }

    func send(_ raw: String) async -> String? {
        if let problem = check(raw) { return problem }
        if status?.preview == true { return SupportChatRules.previewNotice }
        let text = SupportChatRules.cleanText(raw)
        sent.append(Date())
        pending = text
        defer { pending = nil }
        do {
            let m = try await service.send(text: text)
            absorb([m])
            closed = false
            if status?.assistant == true { waitUntil = Date().addingTimeInterval(SupportChatRules.assistantWait) }
            return nil
        } catch let e as APIError {
            if e.code == "CHAT_NOT_FOUND" { restart(); return "O atendimento foi encerrado. Comece uma nova conversa." }
            if e.code == "CHAT_DISABLED" { phase = .off; return nil }
            return e.fieldMessages["text"] ?? e.userMessage
        } catch {
            return APIError.genericMessage
        }
    }
}

struct SupportChatView: View {
    @Environment(SessionStore.self) private var session
    @State private var model: AccountSupportChatModel?
    @State private var draft = ""
    @State private var phoneDraft = ""
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Suporte Orvya")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Suporte Orvya").font(.orvya(.headline))
                    if let line = model?.status?.line {
                        AccountStatusLine(text: line.text, tone: line.online ? .success : .neutral)
                    }
                }
            }
        }
        .task {
            if model == nil {
                let m = AccountSupportChatModel(client: session.client)
                model = m
                await m.load()
                if let known = SupportChatRules.knownPhone(m.status?.phone) { phoneDraft = SupportChatRules.formatPhone(known) }
            }
        }
    }

    @ViewBuilder
    private func content(_ model: AccountSupportChatModel) -> some View {
        switch model.phase {
        case .loading:
            LoadingStateView()
        case let .failed(message):
            OrvyaUnavailableView {
                Label("Não foi possível abrir o chat", systemImage: "exclamationmark.bubble")
            } description: {
                Text(message)
            } actions: {
                Button("Tentar novamente") { Task { await model.load() } }.buttonStyle(.bordered)
            }
        case .off:
            OrvyaUnavailableView {
                Label("Atendimento por e-mail", systemImage: "envelope")
            } description: {
                Text("O chat está fora do ar no momento. Escreva para \(SupportChatRules.supportEmail) que respondemos por lá.")
            } actions: {
                Link("Escrever e-mail", destination: URL(string: "mailto:\(SupportChatRules.supportEmail)")!)
                    .buttonStyle(.bordered)
            }
        case .guided, .talk:
            conversation(model)
        }
    }

    private func conversation(_ model: AccountSupportChatModel) -> some View {
        let name = SupportChatRules.callName(name: session.me?.user.name ?? "", nickname: session.me?.user.nickname)
        let guided = model.phase == .guided
        return VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if guided || model.introPhone != nil {
                            SupportChatBubble(text: SupportChatRules.greeting(name), mine: false, author: nil, at: nil)
                            SupportChatBubble(text: SupportChatRules.phoneQuestion, mine: false, author: nil, at: nil)
                            if let phone = model.phone ?? model.introPhone {
                                SupportChatBubble(text: SupportChatRules.formatPhone(phone), mine: true, author: nil, at: nil)
                                SupportChatBubble(text: SupportChatRules.messageQuestion, mine: false, author: nil, at: nil)
                            }
                        }
                        ForEach(model.messages) { m in
                            if m.isNotice {
                                Text(m.text).font(.orvya(.footnote)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
                            } else {
                                SupportChatBubble(text: m.text, mine: m.isMine, author: m.authorLabel, at: m.at)
                            }
                        }
                        if let pending = model.pending {
                            SupportChatBubble(text: pending, mine: true, author: nil, at: nil).opacity(0.6)
                            Text("Enviando…").font(.orvya(.caption2)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        if let received = model.received {
                            Text(received).font(.orvya(.footnote)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
                        }
                        if model.typing {
                            Text("digitando…").font(.orvya(.caption)).foregroundStyle(.secondary).accessibilityLabel("A equipe está digitando")
                        }
                        if model.closed {
                            Text("Atendimento encerrado. Escreva para reabrir.").font(.orvya(.footnote)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        }
                        if model.status?.preview == true {
                            Text(SupportChatRules.previewNotice).font(.orvya(.footnote)).foregroundStyle(Color.statusWarning).frame(maxWidth: .infinity)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.messages.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: model.phone) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .task(id: model.phase == .talk) { if model.phase == .talk { await model.poll() } }
            OrvyaDivider()
            if let error {
                Text(error).font(.orvya(.footnote)).foregroundStyle(Color.statusDanger).padding(.horizontal).padding(.top, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            composer(model, guided: guided)
        }
    }

    @ViewBuilder
    private func composer(_ model: AccountSupportChatModel, guided: Bool) -> some View {
        if guided && model.phone == nil {
            HStack {
                TextField("Telefone com DDD", text: $phoneDraft)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("support.phone")
                Button("Continuar") {
                    if let e = SupportChatRules.phoneError(phoneDraft) { error = e; return }
                    error = nil
                    model.phone = SupportChatRules.phoneE164(phoneDraft)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.status?.preview == true)
            }
            .padding()
        } else {
            HStack(alignment: .bottom) {
                TextField("Escreva sua mensagem", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .accessibilityIdentifier("support.message")
                if guided {
                    Button("Trocar telefone") { model.phone = nil }
                        .font(.orvya(.caption))
                        .buttonStyle(.borderless)
                }
                Button {
                    Task { await submit(model, guided: guided) }
                } label: {
                    Image(systemName: "paperplane.fill").orvyaActionIcon().frame(width: 44, height: 44)
                }
                .disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.status?.preview == true)
                .accessibilityLabel("Enviar mensagem")
                .accessibilityIdentifier("support.send")
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func submit(_ model: AccountSupportChatModel, guided: Bool) async {
        busy = true
        defer { busy = false }
        let text = draft
        if guided {
            if let problem = await model.start(message: text) {
                error = problem.message
                if problem.field == "phone" { model.phone = nil }
                return
            }
        } else if let problem = await model.send(text) {
            error = problem
            return
        }
        error = nil
        draft = ""
    }
}

/// Balão da conversa. Links http e https viram toque; o texto nunca é interpretado como marcação.
struct SupportChatBubble: View {
    let text: String
    let mine: Bool
    let author: String?
    let at: Date?

    @Environment(SessionStore.self) private var session

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if let author { Text(author).font(.orvya(.caption2, weight: .semibold)).foregroundStyle(author.contains("IA") ? Color.aiViolet : .secondary) }
                Text(Self.attributed(text))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .foregroundStyle(mine ? Color.white : Color.orvyaInk)
                    .tint(mine ? Color.white : Color.brandPrimary)
                    .background(mine ? Color.buttonPrimary : Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.card, style: .continuous))
                    .textSelection(.enabled)
                if let at { Text(BR.time(at, timeZone: session.me?.timeZone ?? .saoPaulo)).font(.orvya(.caption2)).foregroundStyle(.secondary) }
            }
            if !mine { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
    }

    static func attributed(_ text: String) -> AttributedString {
        var out = AttributedString()
        for part in SupportChatRules.linkParts(text) {
            var piece = AttributedString(part.text)
            if let url = part.url {
                piece.link = url
            }
            out += piece
        }
        return out
    }
}
