import Observation
import OrvyaKit
import SwiftUI

/// Estado do chat de suporte: conversa guiada (saudação → telefone → mensagem) sem atendimento aberto; depois, a
/// conversa, consultada a cada 4 s enquanto a tela está aberta (como o web, sem SSE).
@MainActor
@Observable
final class AcctSupportChatModel {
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

/// Conversa com o suporte do Orvya.
struct AcctSupportChatScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: AcctSupportChatModel?
    @State private var draft = ""
    @State private var phoneDraft = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                OLoadingView()
            }
        }
        .navigationTitle("Suporte Orvya")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Suporte Orvya").font(.oHeadline).foregroundStyle(Color.oText)
                    if let line = model?.status?.line {
                        AcctStatusLine(text: line.text, tone: line.online ? .success : .neutral)
                    }
                }
            }
        }
        .task {
            if model == nil {
                let m = AcctSupportChatModel(client: session.client)
                model = m
                await m.load()
                if let known = SupportChatRules.knownPhone(m.status?.phone) { phoneDraft = SupportChatRules.formatPhone(known) }
            }
        }
    }

    @ViewBuilder
    private func content(_ model: AcctSupportChatModel) -> some View {
        switch model.phase {
        case .loading:
            OLoadingView()
        case let .failed(message):
            OEmptyState(icon: .commentAlt, title: "Não foi possível abrir o chat", message: message,
                        actionTitle: "Tentar novamente") { Task { await model.load() } }
        case .off:
            SupportChatOffView()
        case .guided, .talk:
            conversation(model)
        }
    }

    private func conversation(_ model: AcctSupportChatModel) -> some View {
        let name = SupportChatRules.callName(name: session.me?.user.name ?? "", nickname: session.me?.user.nickname)
        let guided = model.phase == .guided
        return VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if guided || model.introPhone != nil {
                            AcctChatBubble(text: SupportChatRules.greeting(name), mine: false, author: nil, at: nil)
                            AcctChatBubble(text: SupportChatRules.phoneQuestion, mine: false, author: nil, at: nil)
                            if let phone = model.phone ?? model.introPhone {
                                AcctChatBubble(text: SupportChatRules.formatPhone(phone), mine: true, author: nil, at: nil)
                                AcctChatBubble(text: SupportChatRules.messageQuestion, mine: false, author: nil, at: nil)
                            }
                        }
                        ForEach(model.messages) { m in
                            if m.isNotice {
                                SupportChatNotice(text: m.text)
                            } else {
                                AcctChatBubble(text: m.text, mine: m.isMine, author: m.authorLabel, at: m.at)
                            }
                        }
                        footerNotes(model)
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(OSpace.page)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.messages.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: model.phone) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .task(id: model.phase == .talk) { if model.phase == .talk { await model.poll() } }
            ODivider()
            if let error {
                Text(error).font(.oFootnote).foregroundStyle(Color.oDanger)
                    .padding(.horizontal, OSpace.page).padding(.top, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            composer(model, guided: guided)
        }
        .oScreenBackground()
    }

    @ViewBuilder
    private func footerNotes(_ model: AcctSupportChatModel) -> some View {
        if let pending = model.pending {
            AcctChatBubble(text: pending, mine: true, author: nil, at: nil).opacity(0.6)
            Text("Enviando…").font(.oCaption).foregroundStyle(Color.oTextMuted).frame(maxWidth: .infinity, alignment: .trailing)
        }
        if let received = model.received { SupportChatNotice(text: received) }
        if model.typing {
            Text("digitando…").font(.oCaption).foregroundStyle(Color.oTextMuted).accessibilityLabel("A equipe está digitando")
        }
        if model.closed { SupportChatNotice(text: "Atendimento encerrado. Escreva para reabrir.") }
        if model.status?.preview == true {
            Text(SupportChatRules.previewNotice).font(.oFootnote).foregroundStyle(Color.oWarning).frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func composer(_ model: AcctSupportChatModel, guided: Bool) -> some View {
        if guided && model.phone == nil {
            HStack(spacing: OSpace.sm) {
                OTextField(nil, text: $phoneDraft, placeholder: "Telefone com DDD", keyboard: .phonePad, contentType: .telephoneNumber,
                           identifier: "support.phone")
                OButton("Continuar") {
                    if let e = SupportChatRules.phoneError(phoneDraft) { error = e; return }
                    error = nil
                    model.phone = SupportChatRules.phoneE164(phoneDraft)
                }
                .disabled(model.status?.preview == true)
            }
            .padding(OSpace.page)
            .background(Color.oCanvas.ignoresSafeArea(edges: .bottom))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .bottom, spacing: OSpace.sm) {
                    TextField("Escreva sua mensagem", text: $draft, axis: .vertical)
                        .font(.oCallout)
                        .lineLimit(1...5)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.oBorder, lineWidth: 1))
                        .accessibilityIdentifier("support.message")
                    Button { Task { await submit(model, guided: guided) } } label: {
                        IconView(.paperPlane, size: 16)
                            .foregroundStyle(Color.oOnPrimary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.oPrimary))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.status?.preview == true)
                    .opacity(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                    .accessibilityLabel("Enviar mensagem")
                    .accessibilityIdentifier("support.send")
                }
                if guided {
                    OTextLink("Trocar telefone") { model.phone = nil }.font(.oFootnote)
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
            .background(Color.oCanvas.ignoresSafeArea(edges: .bottom))
        }
    }

    private func submit(_ model: AcctSupportChatModel, guided: Bool) async {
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

/// Chat fora do ar: atendimento por e-mail.
private struct SupportChatOffView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        OEmptyState(icon: .envelope, title: "Atendimento por e-mail",
                    message: "O chat está fora do ar no momento. Escreva para \(SupportChatRules.supportEmail) que respondemos por lá.",
                    actionTitle: "Escrever e-mail") {
            if let url = URL(string: "mailto:\(SupportChatRules.supportEmail)") { openURL(url) }
        }
    }
}

private struct SupportChatNotice: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.oFootnote)
            .foregroundStyle(Color.oTextMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
    }
}

/// Balão da conversa. Links http e https viram toque; o texto nunca é interpretado como marcação.
struct AcctChatBubble: View {
    let text: String
    let mine: Bool
    let author: String?
    let at: Date?

    @Environment(SessionStore.self) private var session

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 48) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if let author {
                    Text(author).font(.oCaptionMedium).foregroundStyle(author.contains("IA") ? Color.oCaptain : Color.oTextMuted)
                }
                Text(Self.attributed(text))
                    .font(.oCallout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .foregroundStyle(mine ? Color.oOnPrimary : Color.oText)
                    .tint(mine ? Color.oOnPrimary : Color.oPrimaryText)
                    .background(mine ? Color.oPrimary : Color.oSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(mine ? Color.clear : Color.oBorderSubtle, lineWidth: 1))
                    .textSelection(.enabled)
                if let at { Text(BR.time(at, timeZone: session.acctTimeZone)).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
            }
            if !mine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
    }

    static func attributed(_ text: String) -> AttributedString {
        var out = AttributedString()
        for part in SupportChatRules.linkParts(text) {
            var piece = AttributedString(part.text)
            if let url = part.url { piece.link = url }
            out += piece
        }
        return out
    }
}
