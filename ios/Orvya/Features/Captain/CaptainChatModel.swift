import Observation
import OrvyaKit
import SwiftUI

/// Uma conversa com o Assistente: as mensagens guardadas, a resposta que está chegando (eventos SSE), o campo de mensagem
/// (texto, itens citados com @ e a habilidade do /) e as respostas aos cartões de confirmação.
///
/// Cuidados com as respostas (cada uma usa créditos do Assistente do mês): o envio fica bloqueado enquanto uma resposta
/// chega, nada é reenviado sozinho quando a conexão cai (a conversa é relida do servidor) e, sem internet, a mensagem
/// volta para o campo, sem fila para enviar depois. O conteúdo da conversa nunca vai para logs.
@MainActor
@Observable
final class CaptainChatModel {
    private(set) var chat: CaptainChat?
    private(set) var messages: [CaptainMessage] = []
    private(set) var loading = false
    private(set) var loadError: Error?
    private(set) var streaming = false
    /// Mensagem do Assistente que está recebendo os eventos (nova ou a que continua depois de um cartão de confirmação).
    private(set) var liveId: String?
    /// Aviso acima do campo (sem conexão, teto do mês, falha do Assistente).
    var notice: String?
    /// Escolhas nos cartões de confirmação ainda não enviadas (`callId` → confirmou).
    private(set) var choices: [String: Bool] = [:]
    /// Etapas da resposta em curso ("Entendendo o pedido → Lendo o processo → Escrevendo"), como o progresso do web; só
    /// existe enquanto a resposta chega.
    private(set) var progress: CaptainProgress?

    // Campo de mensagem.
    var text = ""
    var mentions: [CaptainMention] = []
    var skill: CaptainSkill?
    /// Análise profunda ligada para a próxima mensagem (o item do "+" ou "/analisar"); desliga depois do envio.
    var deep = false

    private let service: CaptainService
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var stoppedByUser = false

    static let liveKey = "captain-live"
    static let maxMentions = 6

    init(client: APIClient, chat: CaptainChat?) {
        service = CaptainService(client: client)
        self.chat = chat
    }

    var chatId: String? { chat?.id }
    var canSend: Bool {
        !streaming && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || skill != nil)
    }

    /// Última mensagem é do Assistente e terminou: dá para gerar de novo.
    var canRegenerate: Bool {
        guard !streaming, chat != nil, let last = messages.last, !last.isUser else { return false }
        return last.pendingApprovals.isEmpty
    }

    // MARK: - Carga

    func load() async {
        guard let id = chat?.id else { return }
        loading = messages.isEmpty
        defer { loading = false }
        do {
            let detail = try await service.chat(id: id)
            chat = detail.chat
            if !streaming { messages = detail.messages }
            loadError = nil
        } catch APIError.cancelled {
        } catch {
            if messages.isEmpty { loadError = error } else { notice = CaptainErrorText.message(error) }
        }
    }

    func apply(draft: CaptainDraft?, skills: [CaptainSkill]) {
        guard let draft else { return }
        if let m = draft.mention, !mentions.contains(where: { $0.key == m.key }) { mentions.append(m) }
        if let id = draft.skill { skill = skills.first { $0.id == id } }
        if let t = draft.text, text.isEmpty { text = t }
    }

    func addMention(_ m: CaptainMention) {
        guard mentions.count < Self.maxMentions, !mentions.contains(where: { $0.key == m.key }) else { return }
        mentions.append(m)
    }

    func removeMention(_ m: CaptainMention) {
        mentions.removeAll { $0.key == m.key }
    }

    // MARK: - Envio

    func send() {
        guard canSend else { return }
        var draft = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // "/analisar" digitado no começo liga a análise profunda e sai do texto, como no web.
        var deepOn = deep
        if let range = draft.range(of: #"^/analisar(\s+|$)"#, options: [.regularExpression, .caseInsensitive]) {
            draft.removeSubrange(range)
            draft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            deepOn = true
            if draft.isEmpty, mentions.isEmpty, skill == nil {
                // Só "/analisar": liga a análise profunda (a pílula no campo) e espera a pergunta.
                text = ""
                deep = true
                return
            }
        }
        let content = draft
        let sentDeep = deepOn
        let sentMentions = mentions
        let sentSkill = skill
        let input = CaptainChatInput(chatId: chat?.id, content: content.isEmpty ? nil : content, mentions: sentMentions, skill: sentSkill?.id,
                                     deep: sentDeep)
        // A mensagem da pessoa aparece na hora; o servidor devolve a guardada no evento `start`.
        let local = CaptainMessage(id: "local-\(UUID().uuidString)", role: "USER", content: content, mentions: sentMentions, skill: sentSkill?.id)
        messages.append(local)
        text = ""
        mentions = []
        skill = nil
        deep = false
        startStream(service.send(input), liveFrom: nil, localUserId: local.id, firstStep: "Entendendo o pedido") { [weak self] in
            // Falhou antes de começar (sem conexão, teto do mês): a mensagem volta para o campo, sem fila.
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

    /// Pergunta pronta (as sugestões da conversa vazia): envia o texto com os itens citados e a habilidade, como as
    /// sugestões do web.
    func ask(_ question: String, mentions extra: [CaptainMention] = [], skill chosen: CaptainSkill? = nil) {
        guard !streaming else { return }
        text = question
        for m in extra { addMention(m) }
        if let chosen { skill = chosen }
        send()
    }

    /// "Gerar de novo": refaz a última resposta (gasta outros créditos do Assistente).
    func regenerate() {
        guard canRegenerate, let id = chat?.id else { return }
        let removed = messages.last
        if removed?.isUser == false { messages.removeLast() }
        startStream(service.send(CaptainChatInput(chatId: id, content: nil, regenerate: true)), liveFrom: nil, localUserId: nil,
                    firstStep: "Entendendo o pedido") { [weak self] in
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
        startStream(service.decide(messageId: message.id, decisions: decisions), liveFrom: message.id, localUserId: nil,
                    firstStep: decisions.contains(where: \.approved) ? "Gravando o que você autorizou" : "Retomando a resposta",
                    onEarlyFailure: nil)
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

    func cancelAll() {
        task?.cancel()
        task = nil
    }

    // MARK: - Eventos

    private func startStream(_ stream: AsyncThrowingStream<CaptainStreamEvent, Error>, liveFrom existingId: String?, localUserId: String?,
                             firstStep: String, onEarlyFailure: (@MainActor @Sendable () -> Void)?) {
        notice = nil
        streaming = true
        progress = CaptainProgress(first: firstStep)
        stoppedByUser = false
        if let existingId {
            liveId = existingId
        } else {
            liveId = Self.liveKey
            messages.append(CaptainMessage(id: Self.liveKey, role: "ASSISTANT", content: "", status: "STREAMING"))
        }
        task = Task { [weak self] in
            var started = existingId != nil
            do {
                for try await event in stream {
                    guard let self else { return }
                    if case .start = event { started = true }
                    self.handle(event, localUserId: localUserId)
                }
                self?.finishStream()
            } catch {
                guard let self else { return }
                let userStopped = self.stoppedByUser
                if !started, !userStopped {
                    self.messages.removeAll { $0.id == Self.liveKey }
                    onEarlyFailure?()
                    self.notice = CaptainErrorText.message(error)
                    self.finishStream()
                    return
                }
                self.finishStream()
                if !userStopped {
                    self.notice = Self.midStreamMessage(error)
                }
                // A resposta fica guardada no servidor (inteira ou até onde foi): relê sem pedir de novo.
                try? await Task.sleep(for: .milliseconds(userStopped ? 1200 : 400))
                await self.load()
            }
        }
    }

    private static func midStreamMessage(_ error: Error) -> String {
        if let api = error as? APIError, case .network = api {
            return "A conexão caiu. A conversa foi atualizada com o que o Assistente já guardou."
        }
        return CaptainErrorText.message(error)
    }

    private func finishStream() {
        streaming = false
        progress = nil
        if let liveId, liveId == Self.liveKey {
            // Sem `done` (parada ou queda): a resposta parcial fica marcada como interrompida até a releitura.
            if let i = messages.firstIndex(where: { $0.id == liveId }) {
                if messages[i].content.isEmpty && messages[i].parts.isEmpty { messages.remove(at: i) } else { messages[i].status = "STOPPED" }
            }
        }
        liveId = nil
        task = nil
    }

    private func handle(_ event: CaptainStreamEvent, localUserId: String?) {
        switch event {
        case let .start(chat, message):
            if let chat { self.chat = chat }
            if let message, let localUserId, let i = messages.firstIndex(where: { $0.id == localUserId }) { messages[i] = message }
        case let .text(chunk):
            progress?.advance(to: CaptainProgress.writing)
            mutateLive { m in
                if let last = m.parts.indices.last, m.parts[last].type == "text" {
                    m.parts[last].text = (m.parts[last].text ?? "") + chunk
                } else {
                    m.parts.append(CaptainPart(type: "text", text: chunk))
                }
                m.content += chunk
            }
        case let .tool(index, name, label):
            progress?.advance(to: CaptainProgress.phase(tool: name, label: label))
            mutateLive { m in
                let part = CaptainPart(type: "tool", name: name, label: label)
                if index < m.parts.count { m.parts[index] = part } else { m.parts.append(part) }
            }
        case let .toolDone(index, summary):
            mutateLive { m in
                if index < m.parts.count { m.parts[index].summary = summary }
            }
        case let .proposal(p):
            mutateLive { $0.proposals.append(p) }
        case let .approval(index, summary, approval):
            mutateLive { m in
                if index < m.parts.count {
                    m.parts[index].approval = approval
                    m.parts[index].summary = summary
                } else {
                    m.parts.append(CaptainPart(type: "tool", label: approval.title, summary: summary, approval: approval))
                }
            }
        case let .done(message, chat):
            replaceLive(with: message)
            if let chat { self.chat = chat }
        case let .chat(chat):
            // O título automático da conversa nova, depois da primeira resposta.
            if self.chat == nil || self.chat?.id == chat.id { self.chat = chat }
        case let .failed(message, _, assistant):
            if let assistant { replaceLive(with: assistant) }
            notice = message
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
}

/// Etapas de uma resposta em curso, montadas a partir dos eventos (progress.ts do web): a etapa inicial, uma por tipo de
/// consulta (consultas seguidas do mesmo assunto viram uma etapa só) e "Escrevendo" quando o texto começa. O tempo de cada
/// etapa é o do relógio do aparelho.
struct CaptainProgress: Equatable {
    struct Step: Equatable {
        let label: String
        let startedAt: Date
        var endedAt: Date?
    }

    let startedAt: Date
    private(set) var steps: [Step]

    /// Etapa em que o texto da resposta está chegando.
    static let writing = "Escrevendo"
    /// A partir daqui, o progresso avisa que está demorando e lembra que dá para parar.
    static let slowAfter: TimeInterval = 15

    init(first: String, at now: Date = Date()) {
        startedAt = now
        steps = [Step(label: first, startedAt: now)]
    }

    /// Passa para a etapa `label`, fechando a atual; na mesma etapa, nada muda.
    mutating func advance(to label: String, at now: Date = Date()) {
        guard steps.last?.label != label else { return }
        for i in steps.indices where steps[i].endedAt == nil { steps[i].endedAt = now }
        steps.append(Step(label: label, startedAt: now))
    }

    /// Nome da etapa de cada consulta, na linguagem do escritório; sem nome aqui, vale o rótulo do servidor.
    static func phase(tool: String?, label: String?) -> String {
        let phases: [String: String] = [
            "buscar_processos": "Procurando o processo",
            "panorama_processos": "Contando os processos",
            "ver_processo": "Lendo o processo",
            "listar_prazos": "Conferindo prazos",
            "calcular_prazo": "Conferindo prazos",
            "buscar_contatos": "Lendo a ficha do contato",
            "ver_contato": "Lendo a ficha do contato",
            "buscar_atividades": "Conferindo a agenda",
            "ver_atividade": "Conferindo a agenda",
            "buscar_documentos": "Lendo os documentos",
            "ver_documento": "Lendo os documentos",
            "listar_publicacoes": "Lendo as publicações",
            "ver_publicacao": "Lendo as publicações",
            "resumo_financeiro": "Consultando o financeiro",
            "propor_atividade": "Preparando a atividade",
            "gerar_documento": "Gerando o documento",
            "listar_modelos": "Lendo os modelos do escritório",
            "ver_modelo": "Lendo os modelos do escritório",
        ]
        if let tool, let phase = phases[tool] { return phase }
        if let tool, tool.range(of: #"^(criar|editar|mudar|excluir)_"#, options: .regularExpression) != nil {
            return "Preparando a alteração"
        }
        return label?.nilIfBlank ?? "Consultando o escritório"
    }

    /// "8 s", "1 min 05 s".
    static func elapsed(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total < 60 { return "\(total) s" }
        return "\(total / 60) min \(String(format: "%02d", total % 60)) s"
    }
}
