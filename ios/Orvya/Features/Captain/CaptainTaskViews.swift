import OrvyaKit
import SwiftUI

/// Selo da urgência da triagem do Captain (lista e página da publicação).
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

/// Seção "Captain" da página da publicação: a triagem guardada (lida sem gastar resposta), com o resumo, o ato, a
/// providência, o prazo calculado com os feriados do escritório e os pontos de atenção; "Adicionar prazo" abre o
/// formulário já preenchido (nada é criado sozinho). Sem triagem, "Resumir e sugerir prazo" gasta uma resposta. Publicação
/// de processo em segredo de justiça não mostra nada do Captain.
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
                    content(status)
                } header: {
                    CaptainLogo(font: .orvya(.subheadline, weight: .semibold))
                        .textCase(nil)
                } footer: {
                    if triage != nil {
                        Text("Sugestão da IA: confira o texto da publicação antes de agendar.")
                    }
                }
            }
        }
        .task(id: publication.id) { await load() }
    }

    @ViewBuilder private func content(_ status: CaptainStatus) -> some View {
        if let t = triage {
            analysis(t)
        } else if !loaded {
            HStack(spacing: 8) { ProgressView(); Text("Lendo a triagem…").font(.orvya(.footnote)).foregroundStyle(Color.graphite) }
        } else if status.canAnalyzePublications {
            Button {
                confirmAnalyze = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Resumir e sugerir prazo").fontWeight(.semibold)
                        Text("Usa 1 resposta do Captain").font(.orvya(.caption)).foregroundStyle(Color.graphite)
                    }
                    if analyzing { Spacer(); ProgressView() }
                }
            }
            .disabled(analyzing)
            .accessibilityIdentifier("captain.publicacao.resumir")
            .confirmationDialog("Resumir e sugerir prazo?", isPresented: $confirmAnalyze, titleVisibility: .visible) {
                Button("Resumir (1 resposta)") { Task { await analyze() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O Captain lê a publicação e sugere o prazo com os feriados do escritório. Conta uma resposta na franquia do mês.")
            }
        } else {
            Text("Esta publicação ainda não tem triagem do Captain.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
        }
        if status.canChat {
            // Lado a lado, nas pílulas compactas do app (abrem o chat com a publicação citada; nada é enviado sozinho).
            HStack(spacing: 8) {
                Button { ask(CaptainDraft.publication(id: publication.id, label: label)) } label: {
                    Label("Perguntar ao Captain", systemImage: "text.bubble")
                }
                .accessibilityIdentifier("captain.publicacao.perguntar")
                Button { ask(CaptainDraft(mention: CaptainMention(type: "publication", id: publication.id, label: label), skill: "explicar")) } label: {
                    Label("Explicar ao cliente", systemImage: "person.wave.2")
                }
                .accessibilityIdentifier("captain.publicacao.explicar")
            }
            .buttonStyle(CaptainCompactButtonStyle(kind: .secondary))
            .labelStyle(.titleOnly)
        }
    }

    @ViewBuilder private func analysis(_ t: CaptainPublicationTriage) -> some View {
        let r = t.result
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                CaptainUrgencyTag(urgency: r.urgencyValue)
                if let act = r.actLabel?.nilIfBlank { Text(act).font(.orvya(.subheadline, weight: .semibold)) }
                Spacer(minLength: 0)
            }
            if let d = r.actDescription?.nilIfBlank { Text(d).font(.orvya(.footnote)).foregroundStyle(Color.graphite) }
            if !r.summary.isEmpty {
                Text(r.summary).font(.orvya(.body)).foregroundStyle(Color.orvyaInk).textSelection(.enabled)
            }
            if let a = r.action?.nilIfBlank {
                Text("Providência: \(a)").font(.orvya(.subheadline)).foregroundStyle(Color.orvyaInk)
            }
        }
        .accessibilityElement(children: .combine)
        ForEach(Array(r.suggestions.enumerated()), id: \.offset) { _, s in
            suggestionRow(s)
        }
        if let h = r.hearing, r.suggestions.contains(where: { $0.type == "HEARING" || $0.type == "EVENT" }) == false, let date = h.date {
            InfoRow(label: "Audiência", value: [BR.date(date), h.time].compactMap { $0 }.joined(separator: " às "))
        }
        if !r.attention.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pontos de atenção").font(.orvya(.footnote, weight: .semibold)).foregroundStyle(Color.graphite)
                ForEach(Array(r.attention.enumerated()), id: \.offset) { _, a in
                    Text("• \(a)").font(.orvya(.footnote)).foregroundStyle(Color.orvyaInk)
                }
            }
        }
        if let at = t.at {
            Text(t.automatic ? "Triagem automática em \(BR.dateTime(at, timeZone: tz))." : "Análise pedida em \(BR.dateTime(at, timeZone: tz)).")
                .font(.orvya(.caption)).foregroundStyle(Color.graphite)
        } else if t.automatic {
            Text("Triagem automática.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
        }
    }

    @ViewBuilder private func suggestionRow(_ s: CaptainActivitySuggestion) -> some View {
        let type = ActivityType(rawValue: s.type)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                PubActivityTypeIcon(type: type)
                VStack(alignment: .leading, spacing: 2) {
                    Text(type?.label ?? s.type).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                    Text(s.title).font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                    // O vencimento sugerido em destaque: é o que o advogado precisa ver primeiro.
                    if let w = when(s) {
                        Text(w)
                            .font(.orvya(.subheadline, weight: .semibold).monospacedDigit())
                            .foregroundStyle(type == .deadline ? Color.statusDanger : Color.orvyaInk)
                    }
                    if let reason = s.reason?.nilIfBlank {
                        Text(reason).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(4)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if let type, !readOnly, session.member?.canCreateActivity(type) == true {
                Button("Adicionar \(type.label.lowercased())") { add(s, type: type) }
                    .buttonStyle(CaptainCompactButtonStyle(kind: .secondary))
                    .accessibilityHint("Abre o formulário preenchido; nada é criado sozinho.")
                    .accessibilityIdentifier("captain.publicacao.adicionar.\(type.rawValue)")
            }
        }
        .padding(.vertical, 2)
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
        c.description = [s.title.nilIfBlank.map { "Sugestão do Captain: \($0)." }, s.reason?.nilIfBlank].compactMap { $0 }.joined(separator: "\n\n")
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
            // Processo em segredo de justiça (ou sem acesso): nada do Captain nesta publicação.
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

/// "Resumir processo": resposta única do Captain (situação, linha do tempo, próximos passos e pontos de atenção), com o
/// compartilhar do sistema. Pede confirmação antes, porque conta uma resposta na franquia do mês.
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
                    LoadingStateView(message: "O Captain está lendo o processo…")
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
        StateMessageView(title: "Resumir processo", message: "O Captain lê o cadastro, os andamentos e as publicações de \(title) e entrega a situação atual, a linha do tempo, os próximos passos e os pontos de atenção. Usa 1 resposta do Captain.", systemImage: "sparkles") {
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
        return List {
            Group {
                // Cabeçalho dos cartões do Captain, como no web: a marca e o nome em degradê.
                Section {
                    EmptyView()
                } header: {
                    CaptainLogo(font: .orvya(.subheadline, weight: .semibold))
                        .textCase(nil)
                }
                if !r.current.isEmpty {
                    Section("Situação atual") { Text(r.current).textSelection(.enabled) }
                }
                if !r.summary.isEmpty {
                    Section("Resumo") { Text(r.summary).textSelection(.enabled) }
                }
                if !r.timeline.isEmpty {
                    Section("Linha do tempo") {
                        ForEach(Array(r.timeline.enumerated()), id: \.offset) { _, e in
                            VStack(alignment: .leading, spacing: 2) {
                                if let d = e.date { Text(BR.date(d)).font(.orvya(.caption).monospacedDigit()).foregroundStyle(Color.graphite) }
                                Text(e.event).font(.orvya(.subheadline))
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if !r.nextSteps.isEmpty {
                    Section("Próximos passos") { ForEach(Array(r.nextSteps.enumerated()), id: \.offset) { _, t in Text(t) } }
                }
                if !r.attention.isEmpty {
                    Section("Pontos de atenção") { ForEach(Array(r.attention.enumerated()), id: \.offset) { _, t in Text(t) } }
                }
                Section {
                    ForEach(Array(s.notes.enumerated()), id: \.offset) { _, n in Text(n).font(.orvya(.caption)).foregroundStyle(Color.graphite) }
                    Text("Resumo feito pela IA: confira os andamentos antes de usar.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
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
