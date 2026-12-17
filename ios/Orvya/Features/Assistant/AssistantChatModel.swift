import Observation
import OrvyaKit
import SwiftUI

/// Pergunta pronta das sugestões: texto (enviado na hora) e/ou habilidade.
struct AssistantPrompt: Hashable, Identifiable {
    let id: String
    let label: String
    var icon: OIcon = .arrowRight
    var text: String?
    var skill: String?
}

/// Uma conversa com o Assistente: as mensagens guardadas, a resposta que está chegando (eventos SSE), o campo de mensagem
/// (texto, itens citados com @, a habilidade do / e a análise profunda), as respostas aos cartões de confirmação e as
/// ações da conversa (renomear, fixar, excluir).
///
/// Cada resposta usa créditos do mês: o envio fica bloqueado enquanto uma resposta chega, nada é reenviado sozinho
/// quando a conexão cai (a conversa é relida do servidor) e, sem internet, a mensagem volta para o campo.
@MainActor
@Observable
final class AssistantChatModel {
    private(set) var chatId: String?
    private(set) var chat: CaptainChat?
    private(set) var messages: [CaptainMessage] = []
    private(set) var loading = false
    private(set) var loadError: Error?
    private(set) var notFound = false
    private(set) var streaming = false
    /// Mensagem do Assistente que recebe os eventos (nova ou a que continua depois de um cartão de confirmação).
    private(set) var liveId: String?
    /// Quando a resposta atual começou (o tempo do progresso).
    private(set) var liveStartedAt = Date()
    /// Aviso acima do campo (sem conexão, falha do Assistente).
    var notice: String?
    /// Escolhas nos cartões de confirmação ainda não enviadas (`callId` → confirmou).
    private(set) var choices: [String: Bool] = [:]

    // Configuração do chat (habilidades e tipos do @).
    private(set) var config: CaptainChatConfig?
    private(set) var configTried = false

    // Campo de mensagem.
    var text = ""
    var mentions: [CaptainMention] = []
    var skill: CaptainSkill?
    /// Análise profunda ligada para a próxima mensagem (desliga depois do envio).
    var deep = false

    // Estado da interface ligado à conversa.
    var showMentions = false
    var showSkills = false
    /// Habilidade escolhida na folha, aplicada quando ela fecha (a escolha pode abrir a busca do @).
    var pendingSkill: CaptainSkill?
    /// Pedido de foco no campo (a tela observa e foca).
    private(set) var focusToken = 0
    /// Propostas de atividade já criadas nesta tela (`mensagem:índice`).
    var createdProposals: Set<String> = []
    /// Minutas já salvas nos documentos (`mensagem:índice` → id do documento).
    var savedDrafts: [String: String] = [:]

    let service: CaptainService
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var stoppedByUser = false
    @ObservationIgnored private var draft: AssistantDraft?
    @ObservationIgnored private var started = false

    static let liveKey = "assistant-live"
    static let maxMentions = 6
    /// Habilidades que funcionam sem texto nem item: a sugestão já envia.
    static let instantSkills: Set<String> = ["agenda", "publicacoes", "financeiro"]

    init(client: APIClient, chatId: String?, draft: AssistantDraft?) {
        service = CaptainService(client: client)
        self.chatId = chatId
        self.draft = draft
    }

    // MARK: - Situação

    var status: CaptainStatus? { config?.status ?? Badges.shared.assistantStatus }
    var access: AssistantAccess { AssistantAccess.of(status) }
    var skills: [CaptainSkill] { config?.skills ?? [] }
    var mentionTypes: [String] {
        let types = config?.mentionTypes ?? []
        return types.isEmpty ? ["matter", "contact", "activity", "document", "publication"] : types
    }

    /// Conversa nova, ainda sem mensagens.
    var isFresh: Bool { chatId == nil && messages.isEmpty }
    var title: String { chat?.title ?? (chatId == nil ? "Nova conversa" : "Conversa") }

    var canSend: Bool {
        !streaming && access.canChat && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || skill != nil)
    }

    /// A última mensagem é do Assistente, terminou e não gravou nada (refazer repetiria a alteração).
    var canRegenerate: Bool {
        guard !streaming, chatId != nil, access.canChat, let last = messages.last, !last.isUser else { return false }
        let approvals = last.parts.compactMap(\.approval)
        return !approvals.contains { $0.isPending || $0.state == "done" }
    }

    func findSkill(_ id: String?) -> CaptainSkill? {
        guard let id else { return nil }
        return skills.first { $0.id == id }
    }

    // MARK: - Carga

    /// Primeira carga: a configuração do chat, a conversa (se houver) e o rascunho vindo dos detalhes.
    func start() async {
        guard !started else { return }
        started = true
        await loadConfig()
        if chatId != nil { await load() }
        applyDraft()
    }

    func loadConfig() async {
        do {
            config = try await service.chatConfig()
        } catch {
            // Sem a configuração, o campo segue com a situação guardada na sessão.
        }
        configTried = true
    }

    func load() async {
        guard let id = chatId else { return }
        loading = messages.isEmpty
        defer { loading = false }
        do {
            let detail = try await service.chat(id: id)
            chat = detail.chat
            if !streaming { messages = detail.messages }
            loadError = nil
            notFound = false
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if (error as? APIError)?.status == 404 {
                notFound = true
            } else if messages.isEmpty {
                loadError = error
            } else {
                notice = AssistantText.error(error)
            }
        }
    }

    private func applyDraft() {
        guard let draft else { return }
        self.draft = nil
        if let m = draft.mention { addMention(m) }
        if let t = draft.text?.nilIfBlank, text.isEmpty { text = t }
        requestFocus()
    }

    func requestFocus() { focusToken += 1 }

    /// "Nova conversa": limpa a tela (a conversa atual continua guardada no histórico).
    func reset() {
        task?.cancel()
        task = nil
        streaming = false
        liveId = nil
        chatId = nil
        chat = nil
        messages = []
        loadError = nil
        notFound = false
        notice = nil
        choices = [:]
        text = ""
        mentions = []
        skill = nil
        deep = false
        createdProposals = []
        savedDrafts = [:]
        requestFocus()
    }

    // MARK: - Campo

    func addMention(_ m: CaptainMention) {
        guard mentions.count < Self.maxMentions, !mentions.contains(where: { $0.key == m.key }) else { return }
        mentions.append(m)
    }

    func removeMention(_ m: CaptainMention) {
        mentions.removeAll { $0.key == m.key }
    }

    /// Escolha de uma habilidade: a pílula entra no campo; se ela pede um item e nenhum foi citado, abre a busca do @.
    func choose(_ s: CaptainSkill) {
        skill = s
        if s.mention != nil, mentions.isEmpty {
            showMentions = true
        } else {
            requestFocus()
        }
    }

    /// Aplicada quando a folha de habilidades termina de fechar.
    func applyPendingSkill() {
        guard let s = pendingSkill else { return }
        pendingSkill = nil
        choose(s)
    }

    /// Sugestão tocada: texto pronto envia na hora; habilidade "instantânea" também; as demais só entram no campo.
    func run(_ prompt: AssistantPrompt) {
        guard access.canChat, !streaming else { return }
        if let found = findSkill(prompt.skill) { skill = found }
        if let t = prompt.text {
            text = t
            send()
            return
        }
        guard let s = skill else { return }
        if Self.instantSkills.contains(s.id) || (s.mention != nil && !mentions.isEmpty) {
            send()
        } else {
            choose(s)
        }
    }

    // MARK: - Envio

    func send() {
        guard canSend else { return }
        var draftText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var deepOn = deep
        // "/analisar" no começo liga a análise profunda e sai do texto, como no web.
        if let range = draftText.range(of: #"^/analisar(\s+|$)"#, options: [.regularExpression, .caseInsensitive]) {
            draftText.removeSubrange(range)
            draftText = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
            deepOn = true
            if draftText.isEmpty, mentions.isEmpty, skill == nil {
                text = ""
                deep = true
                return
            }
        }
        let content = draftText
        let sentDeep = deepOn
        let sentMentions = mentions
        let sentSkill = skill
        let input = CaptainChatInput(chatId: chatId, content: content.isEmpty ? nil : content, mentions: sentMentions,
                                     skill: sentSkill?.id, deep: sentDeep)
        // A mensagem da pessoa aparece na hora; o servidor devolve a guardada no evento `start`.
        let local = CaptainMessage(id: "local-\(UUID().uuidString)", role: "USER", content: content, mentions: sentMentions,
                                   skill: sentSkill?.id, createdAt: Date())
        messages.append(local)
        text = ""
        mentions = []
        skill = nil
        deep = false
        startStream(service.send(input), liveFrom: nil, localUserId: local.id) { [weak self] in
            // Falhou antes de começar (sem conexão, sem créditos): a mensagem volta para o campo, sem fila.
            guard let self else { return }
            self.messages.removeAll { $0.id == local.id }
            if self.text.isEmpty {
                self.text = content
                self.mentions = sentMentions
                self.skill = sentSkill
                self.deep = sentDeep
            }
        }
    }

    /// "Refazer a resposta": a resposta atual sai e a nova usa outros créditos.
    func regenerate() {
        guard canRegenerate, let id = chatId else { return }
        let removed = messages.last
        if removed?.isUser == false { messages.removeLast() }
        startStream(service.send(CaptainChatInput(chatId: id, content: nil, regenerate: true)), liveFrom: nil, localUserId: nil) { [weak self] in
            if let removed { self?.messages.append(removed) }
        }
    }

    /// Escolha num cartão de confirmação. Com todas as alterações da resposta escolhidas, a decisão vai ao servidor e a
    /// mesma resposta continua (o que não foi confirmado conta como recusado).
    func choose(_ approval: CaptainApproval, in message: CaptainMessage, approved: Bool) {
        guard !streaming, let callId = approval.callId else { return }
        choices[callId] = approved
        let pending = message.pendingApprovals.compactMap(\.callId)
        guard pending.allSatisfy({ choices[$0] != nil }) else { return }
        let decisions = pending.map { CaptainDecision(callId: $0, approved: choices[$0] ?? false) }
        for id in pending { choices[id] = nil }
        startStream(service.decide(messageId: message.id, decisions: decisions), liveFrom: message.id, localUserId: nil, onEarlyFailure: nil)
    }

    func choice(for approval: CaptainApproval) -> Bool? {
        approval.callId.flatMap { choices[$0] }
    }

    /// Parar: fecha a conexão; o servidor guarda a resposta até ali, como interrompida.
    func stop() {
        guard streaming else { return }
        stoppedByUser = true
        task?.cancel()
    }

    // MARK: - Eventos

    private func startStream(_ stream: AsyncThrowingStream<CaptainStreamEvent, Error>, liveFrom existingId: String?, localUserId: String?,
                             onEarlyFailure: (@MainActor @Sendable () -> Void)?) {
        notice = nil
        streaming = true
        stoppedByUser = false
        liveStartedAt = Date()
        if let existingId {
            liveId = existingId
        } else {
            liveId = Self.liveKey
            messages.append(CaptainMessage(id: Self.liveKey, role: "ASSISTANT", content: "", status: "STREAMING", createdAt: Date()))
        }
        task = Task { [weak self] in
            var began = existingId != nil
            do {
                for try await event in stream {
                    guard let self else { return }
                    if case .start = event { began = true }
                    self.handle(event, localUserId: localUserId)
                }
                self?.finishStream()
            } catch {
                guard let self else { return }
                let userStopped = self.stoppedByUser
                if !began, !userStopped {
                    self.messages.removeAll { $0.id == Self.liveKey }
                    onEarlyFailure?()
                    self.notice = AssistantText.error(error)
                    self.finishStream()
                    return
                }
                self.finishStream()
                if !userStopped {
                    if let api = error as? APIError, case .network = api {
                        self.notice = "A conexão caiu. A conversa foi atualizada com o que o Assistente já guardou."
                    } else {
                        self.notice = AssistantText.error(error)
                    }
                }
                // A resposta fica guardada no servidor (inteira ou até onde foi): relê sem pedir de novo.
                try? await Task.sleep(for: .milliseconds(userStopped ? 1200 : 400))
                await self.load()
            }
        }
    }

    private func finishStream() {
        streaming = false
        if let liveId, liveId == Self.liveKey, let i = messages.firstIndex(where: { $0.id == liveId }) {
            // Sem `done` (parada ou queda): a resposta parcial fica marcada como interrompida até a releitura.
            if messages[i].content.isEmpty && messages[i].parts.isEmpty {
                messages.remove(at: i)
            } else {
                messages[i].status = "STOPPED"
            }
        }
        liveId = nil
        task = nil
        // Créditos do mês atualizados (a situação vem junto da configuração do chat).
        Task { [weak self] in await self?.loadConfig() }
    }

    private func handle(_ event: CaptainStreamEvent, localUserId: String?) {
        switch event {
        case let .start(chat, message):
            if let chat {
                self.chat = chat
                chatId = chat.id
            }
            if let message, let localUserId, let i = messages.firstIndex(where: { $0.id == localUserId }) { messages[i] = message }
        case let .text(chunk):
            mutateLive { m in
                if let last = m.parts.indices.last, m.parts[last].type == "text" {
                    m.parts[last].text = (m.parts[last].text ?? "") + chunk
                } else {
                    m.parts.append(CaptainPart(type: "text", text: chunk))
                }
                m.content += chunk
            }
        case let .tool(index, name, label):
            mutateLive { m in
                let part = CaptainPart(type: "tool", name: name, label: label)
                if index >= 0, index < m.parts.count { m.parts[index] = part } else { m.parts.append(part) }
            }
        case let .toolDone(index, summary):
            mutateLive { m in
                if index >= 0, index < m.parts.count { m.parts[index].summary = summary }
            }
        case let .proposal(p):
            mutateLive { $0.proposals.append(p) }
        case let .approval(index, summary, approval):
            mutateLive { m in
                if index >= 0, index < m.parts.count {
                    m.parts[index].approval = approval
                    m.parts[index].summary = summary
                } else {
                    m.parts.append(CaptainPart(type: "tool", label: approval.title, summary: summary, approval: approval))
                }
            }
        case let .done(message, chat):
            replaceLive(with: message)
            if let chat {
                self.chat = chat
                chatId = chat.id
            }
        case let .chat(chat):
            // O título automático da conversa nova, depois da primeira resposta.
            if chatId == nil || chatId == chat.id {
                self.chat = chat
                chatId = chat.id
            }
        case let .failed(message, _, assistant):
            if let assistant { replaceLive(with: assistant) }
            notice = AssistantText.clean(message) ?? AssistantText.genericFailure
        }
    }

    private func mutateLive(_ change: (inout CaptainMessage) -> Void) {
        guard let liveId, let i = messages.firstIndex(where: { $0.id == liveId }) else { return }
        change(&messages[i])
    }

    private func replaceLive(with message: CaptainMessage) {
        if let liveId, let i = messages.firstIndex(where: { $0.id == liveId }) {
            messages[i] = message
        } else if let i = messages.firstIndex(where: { $0.id == message.id }) {
            messages[i] = message
        } else {
            messages.append(message)
        }
        liveId = message.id
    }

    // MARK: - Conversa (renomear, fixar, excluir)

    func rename(_ title: String) async throws {
        guard let id = chatId else { return }
        let clean = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !clean.isEmpty else { return }
        chat = try await service.updateChat(id: id, title: clean)
    }

    func togglePin() async throws {
        guard let id = chatId, let current = chat else { return }
        chat = try await service.updateChat(id: id, pinned: !current.pinned)
    }

    func deleteChat() async throws {
        guard let id = chatId else { return }
        task?.cancel()
        try await service.removeChat(id: id)
    }
}
