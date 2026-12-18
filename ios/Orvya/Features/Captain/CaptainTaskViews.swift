import OrvyaKit
import SwiftUI

/// Selo da urgência da triagem do Assistente (lista e página da publicação).
struct CaptainUrgencyTag: View {
    let urgency: CaptainUrgency

    var body: some View {
        switch urgency {
        case .high: StatusBadge(text: urgency.label, tone: .danger, filled: true)
        case .medium: StatusBadge(text: urgency.label, tone: .warning)
        case .low: StatusBadge(text: urgency.label, tone: .neutral)
        }
    }
}

/// Seção "Assistente" da página da publicação, num bloco só em azul suave (a identidade do Assistente, como o cartão do web):
/// a triagem guardada (lida sem gastar créditos), com a urgência, o ato, o resumo, a providência, as atividades sugeridas
/// em cartões brancos (o prazo calculado com os feriados do escritório; "Adicionar" abre o formulário já preenchido e nada
/// é criado sozinho) e os pontos de atenção; embaixo, a marca do Assistente (abre o chat) e "Explicar ao cliente" em
/// pílulas brancas. Sem triagem, "Resumir e sugerir prazo" usa créditos do Assistente do mês. Publicação de processo em segredo de
/// justiça não mostra nada do Assistente.
struct PublicationCaptainSection: View {
    let publication: Publication
    let addActivity: (ActivityFormRequest) -> Void
    let ask: (CaptainDraft) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var triage: CaptainPublicationTriage?
    @State private var loaded = false
    @State private var secret = false
    @State private var analyzing = false
    @State private var confirmAnalyze = false

    private var status: CaptainStatus? { CaptainStore.shared.status }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        Group {
            if let status, status.isVisible, !secret {
                Section {
                    CaptainBlock(trailing: confidenceText) {
                        content(status)
                    }
                    // As listas do app vão de ponta a ponta (`orvyaCanvas`): o bloco fica nas margens, como os avisos.
                    .listRowInsets(EdgeInsets(top: 6, leading: OrvyaLayout.margin, bottom: 6, trailing: OrvyaLayout.margin))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("captain.publicacao")
                }
            }
        }
        .task(id: publication.id) { await load() }
    }

    /// "Confiança alta/média/baixa" da triagem, à direita do nome, como os selos do cartão do web.
    private var confidenceText: String? {
        guard let c = triage?.result.confidence, let level = CaptainUrgency(rawValue: c) else { return nil }
        return "Confiança \(level.levelLabel.lowercased())"
    }

    @ViewBuilder private func content(_ status: CaptainStatus) -> some View {
        if let t = triage {
            analysis(t)
        } else if !loaded {
            HStack(spacing: 8) {
                ProgressView()
                CaptainShimmerText(text: "Lendo a triagem…", font: .orvya(.footnote))
            }
        } else if status.canAnalyzePublications {
            Button {
                confirmAnalyze = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "text.badge.checkmark")
                        .font(.orvya(.subheadline, weight: .medium))
                        .foregroundStyle(Color.captainAccent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Resumir e sugerir prazo").font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.captainAccent)
                        Text("Usa créditos do Assistente do mês").font(.orvya(.caption)).foregroundStyle(Color.graphite)
                    }
                    Spacer(minLength: 0)
                    if analyzing { ProgressView() }
                }
                .padding(12)
                .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(analyzing)
            .accessibilityIdentifier("captain.publicacao.resumir")
            .confirmationDialog("Resumir e sugerir prazo?", isPresented: $confirmAnalyze, titleVisibility: .visible) {
                Button("Resumir") { Task { await analyze() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O Assistente lê a publicação e sugere o prazo com os feriados do escritório. Usa créditos do Assistente do mês.")
            }
        } else {
            Text("Esta publicação ainda não tem triagem do Assistente.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
        }
        if status.canChat {
            // Lado a lado, em pílulas brancas (abrem o chat com a publicação citada; nada é enviado sozinho): a conversa
            // só com a marca do Assistente, sem texto (pedido do dono do produto em 18/12/2026), e "Explicar ao cliente".
            HStack(spacing: 8) {
                Button { ask(CaptainDraft.publication(id: publication.id, label: label)) } label: {
                    CaptainEmblemMark(size: 18)
                        .frame(width: 40, height: 40)
                        .background(Color.orvyaCard, in: Circle())
                        .overlay(Circle().strokeBorder(Color.captainBlockBorder, lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Conversar com o Assistente sobre a publicação")
                .accessibilityIdentifier("captain.publicacao.perguntar")
                Button { ask(CaptainDraft(mention: CaptainMention(type: "publication", id: publication.id, label: label), skill: "explicar")) } label: {
                    Text("Explicar ao cliente")
                }
                .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .captainAccent, fill: .orvyaCard))
                .accessibilityIdentifier("captain.publicacao.explicar")
            }
        }
    }

    @ViewBuilder private func analysis(_ t: CaptainPublicationTriage) -> some View {
        let r = t.result
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                CaptainUrgencyTag(urgency: r.urgencyValue)
                if let act = r.actLabel?.nilIfBlank {
                    Text(act).font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                }
                Spacer(minLength: 0)
            }
            if let d = r.actDescription?.nilIfBlank { Text(d).font(.orvya(.footnote)).foregroundStyle(Color.graphite) }
            if !r.summary.isEmpty {
                Text(r.summary).font(.orvya(.body)).foregroundStyle(Color.orvyaInk).textSelection(.enabled)
            }
            if let a = r.action?.nilIfBlank {
                (Text("Providência: ").fontWeight(.semibold) + Text(a))
                    .font(.orvya(.subheadline)).foregroundStyle(Color.orvyaInk)
            }
        }
        .accessibilityElement(children: .combine)
        ForEach(Array(r.suggestions.enumerated()), id: \.offset) { _, s in
            suggestionCard(s)
        }
        if let h = r.hearing, r.suggestions.contains(where: { $0.type == "HEARING" || $0.type == "EVENT" }) == false, let date = h.date {
            (Text("Audiência: ").fontWeight(.semibold) + Text([BR.date(date), h.time].compactMap { $0 }.joined(separator: " às ")))
                .font(.orvya(.subheadline).monospacedDigit()).foregroundStyle(Color.orvyaInk)
        }
        if !r.attention.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pontos de atenção").font(.orvya(.footnote, weight: .semibold)).foregroundStyle(Color.captainAccent)
                ForEach(Array(r.attention.enumerated()), id: \.offset) { _, a in
                    Text("• \(a)").font(.orvya(.footnote)).foregroundStyle(Color.orvyaInk)
                }
            }
            .accessibilityElement(children: .combine)
        }
        Text(footnote(t)).font(.orvya(.caption)).foregroundStyle(Color.graphite)
    }

    private func footnote(_ t: CaptainPublicationTriage) -> String {
        let when = t.at.map { " em \(BR.dateTime($0, timeZone: tz))" } ?? ""
        return (t.automatic ? "Triagem automática do Assistente\(when)." : "Análise do Assistente\(when).") + " Confira o texto da publicação antes de agendar."
    }

    /// Atividade sugerida num cartão branco dentro do bloco azul: o tipo, o título, o vencimento em destaque (é o que o
    /// advogado precisa ver primeiro), o porquê e "Adicionar".
    @ViewBuilder private func suggestionCard(_ s: CaptainActivitySuggestion) -> some View {
        let type = ActivityType(rawValue: s.type)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                PubActivityTypeIcon(type: type)
                VStack(alignment: .leading, spacing: 2) {
                    Text(type?.label ?? s.type).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                    Text(s.title).font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                    if let w = when(s) {
                        Text(w)
                            .font(.orvya(.subheadline, weight: .semibold).monospacedDigit())
                            .foregroundStyle(type == .deadline ? Color.statusDanger : Color.orvyaInk)
                    }
                    if let reason = s.reason?.nilIfBlank {
                        Text(reason).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(4)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if let type, !readOnly, session.member?.canCreateActivity(type) == true {
                Button("Adicionar \(type.label.lowercased())") { add(s, type: type) }
                    .buttonStyle(CaptainCompactButtonStyle(kind: .primary, tint: .captainAction))
                    .accessibilityHint("Abre o formulário preenchido; nada é criado sozinho.")
                    .accessibilityIdentifier("captain.publicacao.adicionar.\(type.rawValue)")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func when(_ s: CaptainActivitySuggestion) -> String? {
        if let start = s.startAt { return BR.dateTime(start, timeZone: tz) }
        if let due = s.dueDate { return "Vence em \(BR.date(due))" }
        return nil
    }

    private var label: String {
        "Publicação de \(BR.date(publication.publishedAt, timeZone: tz))"
    }

    private func add(_ s: CaptainActivitySuggestion, type: ActivityType) {
        var c = ActivityFormContext()
        c.date = s.dueDate ?? s.startAt.map { LocalDate($0, timeZone: tz) }
        c.start = s.startAt
        if let m = publication.matter { c.matter = SuggestOption(id: m.id, label: m.label, sublabel: m.sublabel, kind: "MATTER") }
        c.publicationId = publication.id
        c.description = [s.title.nilIfBlank.map { "Sugestão do Assistente: \($0)." }, s.reason?.nilIfBlank].compactMap { $0 }.joined(separator: "\n\n")
        addActivity(ActivityFormRequest(type: type, editId: nil, context: c))
    }

    // MARK: Dados

    private func load() async {
        guard CaptainStore.shared.status?.isVisible == true else {
            loaded = true
            return
        }
        do {
            triage = try await CaptainService(client: session.client).triage(publicationId: publication.id)
            secret = false
        } catch let e as APIError where e.code == "CAPTAIN_SECRECY" || e.isForbidden || e.isNotFound {
            // Processo em segredo de justiça (ou sem acesso): nada do Assistente nesta publicação.
            secret = true
        } catch {
            // Sem triagem por ora; a página segue normal.
        }
        loaded = true
    }

    private func analyze() async {
        guard !analyzing else { return }
        analyzing = true
        defer { analyzing = false }
        do {
            triage = try await CaptainService(client: session.client).analyzePublication(id: publication.id)
        } catch let e as APIError where e.code == "CAPTAIN_SECRECY" {
            secret = true
            toasts.error(e)
        } catch {
            toasts.error(CaptainErrorText.message(error))
        }
    }
}

/// "Resumir processo": resposta única do Assistente (situação, linha do tempo, próximos passos e pontos de atenção), em
/// blocos azuis suaves (a identidade do Assistente), com o compartilhar do sistema. Pede confirmação antes, porque usa
/// créditos do Assistente do mês.
struct MatterCaptainSummarySheet: View {
    let matterId: String
    let title: String

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var summary: CaptainMatterSummary?
    @State private var error: Error?
    @State private var running = false

    var body: some View {
        NavigationStack {
            Group {
                if let summary {
                    result(summary)
                } else if running {
                    LoadingStateView(message: "O Assistente está lendo o processo…")
                } else {
                    intro
                }
            }
            .navigationTitle("Resumo do processo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() }
                if let summary {
                    ToolbarItem(placement: .topBarTrailing) { Group {
                        ShareLink(item: shareText(summary)) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                    }.orvyaHeaderTint() }
                }
            }
        }
    }

    private var intro: some View {
        StateMessageView(title: "Resumir processo", message: "O Assistente lê o cadastro, os andamentos e as publicações de \(title) e entrega a situação atual, a linha do tempo, os próximos passos e os pontos de atenção. Usa créditos do Assistente do mês.", systemImage: "sparkles") {
            VStack(spacing: 8) {
                if let error {
                    Text(CaptainErrorText.message(error)).font(.orvya(.footnote)).foregroundStyle(Color.statusDanger).multilineTextAlignment(.center)
                }
                Button("Gerar resumo") { Task { await run() } }
                    .buttonStyle(.orvyaPrimary)
                    .frame(maxWidth: 260)
                    .accessibilityIdentifier("captain.processo.gerar")
            }
        }
    }

    private func result(_ s: CaptainMatterSummary) -> some View {
        let r = s.result
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // O primeiro bloco leva a marca e o nome do Assistente; os demais, só o título da parte.
                CaptainBlock(trailing: "Resumo do processo") {
                    if !r.current.isEmpty { part("Situação atual") { Text(r.current) } }
                    if !r.summary.isEmpty { part("Resumo") { Text(r.summary) } }
                    if r.current.isEmpty, r.summary.isEmpty {
                        Text("O Assistente não encontrou o que resumir neste processo.").font(.orvya(.subheadline)).foregroundStyle(Color.graphite)
                    }
                }
                if !r.timeline.isEmpty {
                    CaptainBlock(showsHeader: false) {
                        sectionTitle("Linha do tempo")
                        ForEach(Array(r.timeline.enumerated()), id: \.offset) { _, e in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(e.date.map { BR.date($0) } ?? "—")
                                    .font(.orvya(.caption, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(Color.captainAccent)
                                    .frame(minWidth: 74, alignment: .leading)
                                Text(e.event).font(.orvya(.subheadline)).foregroundStyle(Color.orvyaInk)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if !r.nextSteps.isEmpty {
                    CaptainBlock(showsHeader: false) {
                        sectionTitle("Próximos passos")
                        bullets(r.nextSteps)
                    }
                }
                if !r.attention.isEmpty {
                    CaptainBlock(showsHeader: false) {
                        sectionTitle("Pontos de atenção")
                        bullets(r.attention)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(s.notes.enumerated()), id: \.offset) { _, n in Text(n) }
                    Text("Resumo feito pela IA: confira os andamentos antes de usar.")
                }
                .font(.orvya(.caption))
                .foregroundStyle(Color.graphite)
                .padding(.horizontal, 4)
            }
            .textSelection(.enabled)
            .padding(OrvyaLayout.margin)
        }
        .background(Color.orvyaCanvas)
        .accessibilityIdentifier("captain.processo.resumo")
    }

    /// Parte do primeiro bloco: o título pequeno no azul do Assistente e o texto.
    private func part(_ heading: String, @ViewBuilder _ body: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle(heading)
            body()
                .font(.orvya(.body))
                .foregroundStyle(Color.orvyaInk)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.orvya(.footnote, weight: .semibold))
            .foregroundStyle(Color.captainAccent)
            .accessibilityAddTraits(.isHeader)
    }

    private func bullets(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, t in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Color.captainAccent).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1.5 }
                    Text(t).font(.orvya(.subheadline)).foregroundStyle(Color.orvyaInk)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func shareText(_ s: CaptainMatterSummary) -> String {
        let r = s.result
        var parts = ["Resumo do processo \(title)"]
        if !r.current.isEmpty { parts.append("Situação atual: \(r.current)") }
        if !r.summary.isEmpty { parts.append(r.summary) }
        if !r.nextSteps.isEmpty { parts.append("Próximos passos:\n" + r.nextSteps.map { "• \($0)" }.joined(separator: "\n")) }
        return parts.joined(separator: "\n\n")
    }

    private func run() async {
        guard !running else { return }
        running = true
        defer { running = false }
        do {
            summary = try await CaptainService(client: session.client).summarizeMatter(id: matterId)
            error = nil
        } catch {
            self.error = error
        }
    }
}
