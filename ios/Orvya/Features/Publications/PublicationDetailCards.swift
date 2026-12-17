import OrvyaKit
import SwiftUI

// Cartões da página da publicação: Assistente, Processo, Atividades e Texto.

// MARK: - Assistente

/// Triagem guardada do Assistente (não gasta créditos), "Resumir e sugerir prazo" quando não houver, atividades
/// sugeridas com "Adicionar" e os atalhos para o chat.
struct PubCaptainCard: View {
    let publication: Publication
    let status: CaptainStatus
    let readOnly: Bool
    let onAdd: (PubSuggested) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var triage: CaptainPublicationTriage?
    @State private var loaded = false
    @State private var secret = false
    @State private var analyzing = false
    @State private var confirmAnalyze = false

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var label: String { "Publicação de \(BR.date(publication.publishedAt, timeZone: tz))" }

    var body: some View {
        Group {
            if !secret {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    header
                    content
                    if status.canChat { chatButtons }
                }
                .padding(OSpace.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.oCaptainSoft, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oCaptain.opacity(0.25), lineWidth: 1))
                .accessibilityIdentifier("publication.assistant")
            }
        }
        .task { await load() }
        .confirmationDialog("Resumir e sugerir prazo?", isPresented: $confirmAnalyze, titleVisibility: .visible) {
            Button("Resumir") { Task { await analyze() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O Assistente lê a publicação e sugere o prazo com os feriados do escritório. Usa créditos do Assistente do mês.")
        }
    }

    private var header: some View {
        HStack(spacing: OSpace.sm) {
            IconView(.captain, size: 18).foregroundStyle(Color.oCaptain)
            Text("Assistente").font(.oHeadline).foregroundStyle(Color.oText)
            Spacer(minLength: 0)
            if let c = triage?.result.confidence, let level = CaptainUrgency(rawValue: c) {
                OBadge("Confiança \(level.levelLabel.lowercased())", tone: .captain, style: .outline)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let t = triage {
            analysis(t)
        } else if !loaded {
            HStack(spacing: OSpace.sm) {
                ProgressView()
                Text("Lendo a triagem…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        } else if status.canAnalyzePublications, !readOnly {
            Button { confirmAnalyze = true } label: {
                HStack(spacing: OSpace.md) {
                    IconView(.sparkles, size: 18).foregroundStyle(Color.oCaptain)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Resumir e sugerir prazo").font(.oSubheadlineMedium).foregroundStyle(Color.oCaptain)
                        Text("Usa créditos do Assistente do mês").font(.oCaption).foregroundStyle(Color.oTextMuted)
                    }
                    Spacer(minLength: 0)
                    if analyzing { ProgressView() }
                }
                .padding(OSpace.md)
                .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(analyzing)
            .accessibilityIdentifier("publication.assistant.analyze")
        } else {
            Text("Esta publicação ainda não tem triagem do Assistente.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    @ViewBuilder private func analysis(_ t: CaptainPublicationTriage) -> some View {
        let r = t.result
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: OSpace.sm) {
                OBadge(r.urgencyValue.label, tone: PubStyle.urgencyTone(r.urgencyValue), style: .soft)
                if let act = r.actLabel?.nilIfBlank {
                    Text(act).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                }
            }
            if let d = r.actDescription?.nilIfBlank {
                Text(d).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if !r.summary.isEmpty {
                Text(r.summary).font(.oCallout).foregroundStyle(Color.oText).textSelection(.enabled)
            }
            if let a = r.action?.nilIfBlank {
                (Text("Providência: ").font(.oSubheadlineMedium) + Text(a).font(.oSubheadline))
                    .foregroundStyle(Color.oText)
            }
        }
        ForEach(Array(r.suggestions.enumerated()), id: \.offset) { _, s in
            suggestionCard(s)
        }
        if let h = r.hearing, let date = h.date, !r.suggestions.contains(where: { $0.type == "HEARING" || $0.type == "EVENT" }) {
            let parts: [String] = [BR.date(date), h.time].compactMap { $0 }
            (Text("Audiência: ").font(.oSubheadlineMedium) + Text(parts.joined(separator: " às ")).font(.oSubheadline))
                .foregroundStyle(Color.oText)
        }
        if !r.attention.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pontos de atenção").font(.oFootnoteMedium).foregroundStyle(Color.oCaptain)
                ForEach(Array(r.attention.enumerated()), id: \.offset) { _, a in
                    Text("• \(a)").font(.oFootnote).foregroundStyle(Color.oText)
                }
            }
        }
        Text(footnote(t)).font(.oCaption).foregroundStyle(Color.oTextMuted)
    }

    private func footnote(_ t: CaptainPublicationTriage) -> String {
        let when = t.at.map { " em \(BR.dateTime($0, timeZone: tz))" } ?? ""
        let head = t.automatic ? "Triagem automática do Assistente\(when)." : "Análise do Assistente\(when)."
        return head + " Confira o texto da publicação antes de agendar."
    }

    private func suggestionCard(_ s: CaptainActivitySuggestion) -> some View {
        let type = ActivityType(rawValue: s.type)
        return VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(alignment: .top, spacing: 10) {
                PubActivityTypeIcon(type: type)
                VStack(alignment: .leading, spacing: 2) {
                    Text(type?.label ?? s.type).font(.oCaption).foregroundStyle(Color.oTextMuted)
                    Text(s.title).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    if let w = when(s) {
                        Text(w).font(.oSubheadlineMedium).monospacedDigit()
                            .foregroundStyle(type == .deadline ? Color.oDangerText : Color.oText)
                    }
                    if let reason = s.reason?.nilIfBlank {
                        Text(reason).font(.oCaption).foregroundStyle(Color.oTextMuted).lineLimit(4)
                    }
                }
                Spacer(minLength: 0)
            }
            if let type, !readOnly, session.member?.canCreateActivity(type) == true {
                OButton("Adicionar \(type.label.lowercased())", icon: .plus, size: .small) { add(s, type: type) }
                    .accessibilityHint("Abre o formulário preenchido; nada é criado sozinho.")
            }
        }
        .padding(OSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
    }

    private func when(_ s: CaptainActivitySuggestion) -> String? {
        if let start = s.startAt { return BR.dateTime(start, timeZone: tz) }
        if let due = s.dueDate { return "Vence em \(BR.date(due))" }
        return nil
    }

    private var chatButtons: some View {
        HStack(spacing: OSpace.sm) {
            OButton("Perguntar", icon: .commentDot, variant: .outline, size: .small) {
                router.push(.assistantChat(id: nil, draft: .publication(id: publication.id, label: label)))
            }
            .accessibilityLabel("Perguntar ao Assistente")
            .accessibilityIdentifier("publication.assistant.ask")
            OButton("Explicar ao cliente", variant: .outline, size: .small) {
                let draft = AssistantDraft(mention: CaptainMention(type: "publication", id: publication.id, label: label),
                                           text: "Explique esta publicação ao cliente em linguagem simples.")
                router.push(.assistantChat(id: nil, draft: draft))
            }
        }
    }

    private func add(_ s: CaptainActivitySuggestion, type: ActivityType) {
        let note = [s.title.nilIfBlank.map { "Sugestão do Assistente: \($0)." }, s.reason?.nilIfBlank]
            .compactMap { $0 }.joined(separator: "\n\n")
        onAdd(PubSuggested(publication: publication, type: type, title: s.title, dueDate: s.dueDate, startAt: s.startAt,
                           note: note.nilIfBlank))
    }

    private func load() async {
        guard !loaded else { return }
        do {
            triage = try await CaptainService(client: session.client).triage(publicationId: publication.id)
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
            toasts.error(error)
        }
    }
}

// MARK: - Processo

/// Processo da publicação: vinculado (trocar), sugerido pelo mesmo número (vincular), escolher outro ou buscar nos
/// tribunais e vincular.
struct PubMatterCard: View {
    let model: PubDetailModel
    let readOnly: Bool

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var changing = false
    @State private var choice: PickedEntity?
    @State private var linking = false
    @State private var matterError: String?

    var body: some View {
        if let p = model.publication {
            OSectionCard("Processo", icon: .folder) {
                content(p)
            }
            .onChange(of: p.id) { _, _ in
                changing = false
                choice = nil
                matterError = nil
            }
        }
    }

    @ViewBuilder private func content(_ p: Publication) -> some View {
        let open = p.statusValue != .assigned
        let canLink = open && !readOnly
        let suggestion = p.matter == nil && open ? p.matterSuggestion : nil
        let choosing = canLink && (changing || (p.matter == nil && suggestion == nil))
        VStack(alignment: .leading, spacing: OSpace.md) {
            if let m = p.matter, !changing {
                linked(p, m, canLink: canLink)
            }
            if let s = suggestion, !changing {
                suggested(p, s, canLink: canLink)
            }
            if p.matter == nil, suggestion == nil, !choosing {
                Text(p.statusValue == .assigned ? "Concluída sem processo vinculado." : "Esta publicação não está vinculada a um processo.")
                    .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
            if choosing {
                chooser(p, hasCurrent: p.matter != nil || suggestion != nil)
            }
        }
    }

    @ViewBuilder private func linked(_ p: Publication, _ m: PublicationMatterRef, canLink: Bool) -> some View {
        NavigationLink(value: AppRoute.matter(id: m.id)) {
            HStack(spacing: OSpace.sm) {
                Text(m.fullTitle(processNumber: p.processNumber))
                    .font(.oCalloutMedium)
                    .foregroundStyle(Color.oPrimaryText)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                OChevron()
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("publication.matter")
        if p.statusValue == .received {
            Text("Ao concluir, a publicação entra nos andamentos deste processo.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        } else if p.statusValue == .assigned {
            NavigationLink(value: AppRoute.matter(id: m.id, tab: "events")) {
                Text("A publicação está nos andamentos do processo. Ver andamentos").font(.oFootnote).foregroundStyle(Color.oPrimaryText)
            }
            .buttonStyle(.plain)
        }
        if canLink {
            OButton("Trocar processo", icon: .exchange, variant: .outline, size: .small) {
                changing = true
                choice = nil
                matterError = nil
            }
            .disabled(linking)
        }
    }

    @ViewBuilder private func suggested(_ p: Publication, _ s: PublicationMatterRef, canLink: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Processo com o mesmo número").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            NavigationLink(value: AppRoute.matter(id: s.id)) {
                Text(s.fullTitle(processNumber: p.processNumber)).font(.oCalloutMedium).foregroundStyle(Color.oPrimaryText)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
        }
        if canLink {
            HStack(spacing: OSpace.sm) {
                OButton("Vincular a este processo", icon: .link, size: .small, isLoading: linking) {
                    Task { await link(s.id) }
                }
                .accessibilityIdentifier("publication.linkSuggested")
                OButton("Escolher outro", variant: .ghost, size: .small) { changing = true }
                    .disabled(linking)
            }
        }
    }

    @ViewBuilder private func chooser(_ p: Publication, hasCurrent: Bool) -> some View {
        if !hasCurrent {
            Text("Vincule a publicação ao processo dela: ao concluir, ela entra nos andamentos do processo.")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        OEntityField(hasCurrent ? "Novo processo" : "Processo", type: .matter, selection: $choice,
                     placeholder: "Título ou número", error: matterError, identifier: "publication.matterPicker")
            .onChange(of: choice) { _, _ in matterError = nil }
        HStack(spacing: OSpace.sm) {
            OButton("Vincular", icon: .link, size: .small, isLoading: linking) {
                if let c = choice { Task { await link(c.id) } }
            }
            .disabled(choice == nil)
            .accessibilityIdentifier("publication.link")
            if hasCurrent {
                OButton("Cancelar", variant: .cancel, size: .small) {
                    changing = false
                    choice = nil
                    matterError = nil
                }
                .disabled(linking)
            }
        }
        if let number = p.processNumber, p.matter == nil, !hasCurrent {
            Text("Nenhum processo cadastrado com o número \(number).").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            if canAutoLink(p) {
                OButton(model.autoLinking ? "Buscando processo…" : "Buscar e vincular processo", icon: .search, variant: .outline,
                        size: .small, isLoading: model.autoLinking) {
                    Task { await autoLink() }
                }
                .accessibilityIdentifier("publication.autoLink")
                Text("Busca o número nos tribunais, cadastra o processo encontrado e vincula a publicação.")
                    .font(.oCaption).foregroundStyle(Color.oTextSubtle)
            }
        }
    }

    private func canAutoLink(_ p: Publication) -> Bool {
        p.cnjNumber != nil && session.me?.feature("lawsuitSearch") != false && session.member?.can(.recordsCreate) == true
    }

    private func link(_ matterId: String) async {
        guard !linking else { return }
        linking = true
        defer { linking = false }
        do {
            let updated = try await model.link(matterId: matterId)
            changing = false
            choice = nil
            matterError = nil
            toasts.success(updated.matter.map { "Publicação vinculada ao processo \($0.label)." } ?? "Publicação vinculada ao processo.")
            ChangeFeed.shared.bump(.publications)
        } catch let e as APIError {
            matterError = e.fieldMessages["matterId"]
            toasts.error(e)
        } catch {
            toasts.error(error)
        }
    }

    private func autoLink() async {
        toasts.info("Buscando o processo nos tribunais…")
        do {
            switch try await model.autoLink() {
            case .linked:
                toasts.success("Processo cadastrado e vinculado à publicação.")
                ChangeFeed.shared.bump(.publications)
                ChangeFeed.shared.bump(.matters)
                ChangeFeed.shared.bump(.lawsuitSearches)
            case .pending:
                toasts.info("A busca ainda está em andamento. Importe o processo pelo Monitor de buscas quando terminar.")
                ChangeFeed.shared.bump(.lawsuitSearches)
            case let .notFound(message):
                toasts.error(message)
            }
        } catch is CancellationError {
        } catch APIError.cancelled {
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Atividades

/// Atividades sugeridas pelo texto (recebida), "Criar atividades e concluir", atividades já criadas e "Adicionar".
struct PubActivitiesCard: View {
    let publication: Publication
    let model: PubDetailModel
    let readOnly: Bool
    let onAssign: () -> Void
    let onAdd: (ActivityType) -> Void

    @Environment(SessionStore.self) private var session

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var received: Bool { publication.statusValue == .received }
    private var creatableTypes: [ActivityType] {
        guard !readOnly, publication.statusValue != .rejected else { return [] }
        return ActivityType.scheduled.filter { session.member?.canCreateActivity($0) != false }
    }

    var body: some View {
        OSectionCard(received && !(model.suggestions ?? []).isEmpty ? "Sugestões a partir do texto" : "Atividades", icon: .checkSquare) {
            addMenu
        } content: {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if received { suggestionsBlock }
                existing
            }
        }
    }

    @ViewBuilder private var addMenu: some View {
        if !creatableTypes.isEmpty {
            Menu {
                ForEach(creatableTypes, id: \.self) { t in
                    Button { onAdd(t) } label: { pubLabel(t.label, PubStyle.icon(t)) }
                }
            } label: {
                HStack(spacing: 4) {
                    IconView(.plus, size: 14)
                    Text("Adicionar").font(.oFootnoteMedium)
                }
                .foregroundStyle(Color.oPrimaryText)
            }
            .accessibilityLabel(received ? "Adicionar atividade sem concluir a publicação" : "Adicionar atividade")
            .accessibilityIdentifier("publication.addActivity")
        }
    }

    @ViewBuilder private var suggestionsBlock: some View {
        if model.suggestionsLoading {
            HStack(spacing: OSpace.sm) {
                ProgressView()
                Text("Lendo prazos e datas do texto…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        } else if let list = model.suggestions, !list.isEmpty {
            ForEach(Array(list.enumerated()), id: \.offset) { _, s in
                HStack(alignment: .top, spacing: 10) {
                    PubActivityTypeIcon(type: s.activityType)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                        Text("\(s.activityType?.label ?? s.type) · \(PubDates.when(type: s.type, dueDate: s.dueDate, startAt: s.startAt, allDay: false, tz: tz))")
                            .font(.oCaption)
                            .monospacedDigit()
                            .foregroundStyle(s.type == ActivityType.deadline.rawValue ? Color.oDangerText : Color.oTextMuted)
                        if let r = s.reason, !r.isEmpty {
                            Text(r).font(.oCaption).foregroundStyle(Color.oTextMuted).lineLimit(3)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        if !readOnly {
            OButton(assignTitle, icon: .calendarCheck, variant: .outline, size: .small, action: onAssign)
                .disabled(model.suggestionsLoading)
                .accessibilityIdentifier("publication.assign")
        }
    }

    private var assignTitle: String {
        let n = model.suggestions?.count ?? 0
        if n == 0 { return "Criar atividades e concluir" }
        return n == 1 ? "Revisar e criar a atividade" : "Revisar e criar as \(n) atividades"
    }

    @ViewBuilder private var existing: some View {
        let visible = publication.activities ?? []
        let hidden = max(0, publication.activitiesCount - visible.count)
        if !visible.isEmpty {
            if received { ODivider() }
            ForEach(visible) { a in
                NavigationLink(value: AppRoute.activity(id: a.id)) {
                    PubActivityRow(activity: a, tz: tz)
                }
                .buttonStyle(.plain)
            }
        }
        if !received, visible.isEmpty, hidden == 0 {
            Text("Nenhuma atividade criada a partir desta publicação.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
        }
        if hidden > 0 {
            Text(hidden == 1 ? "Mais 1 atividade que você não tem acesso para ver." : "Mais \(hidden) atividades que você não tem acesso para ver.")
                .font(.oCaption).foregroundStyle(Color.oTextSubtle)
        }
    }
}

private struct PubActivityRow: View {
    let activity: PublicationActivity
    let tz: TimeZone

    var body: some View {
        let a = activity
        HStack(alignment: .top, spacing: 10) {
            PubActivityTypeIcon(type: a.activityType)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.oSubheadlineMedium).foregroundStyle(Color.oText).strikethrough(a.status == "CANCELED")
                Text(detail).font(.oCaption).monospacedDigit().foregroundStyle(Color.oTextMuted)
            }
            Spacer(minLength: 0)
            if a.status == "DONE" { OBadge("Concluída", tone: .success) }
            if a.status == "CANCELED" { OBadge("Cancelada", tone: .danger) }
            OChevron()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(a.activityType?.label ?? a.type): \(a.title)")
    }

    private var detail: String {
        let when = PubDates.when(type: activity.type, dueDate: activity.dueDate, startAt: activity.startAt, allDay: activity.allDay, tz: tz)
        return [when, activity.responsibleName].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Texto

/// Dados da publicação e o texto completo selecionável, com os prazos e as datas em destaque.
struct PubTextCard: View {
    let publication: Publication
    let tz: TimeZone
    let query: String?
    @State private var highlight = true

    var body: some View {
        let p = publication
        let text = PubText.plain(p.content)
        let hasRules = !PubText.marks(in: text, query: nil, rules: true).isEmpty
        OSectionCard("Texto da publicação", icon: .fileAlt) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                info(p)
                ODivider()
                if text.isEmpty {
                    Text("Conteúdo da publicação não informado.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                } else {
                    if hasRules {
                        OToggleRow("Destacar prazos e datas", isOn: $highlight, identifier: "publication.highlight")
                    }
                    Text(PubText.highlighted(text, query: query, rules: highlight))
                        .font(.oBody)
                        .foregroundStyle(Color.oText)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("publication.text")
                }
            }
        }
    }

    @ViewBuilder private func info(_ p: Publication) -> some View {
        OInfoRow(p.source == "DJEN" ? "Disponibilizada em" : "Data da publicação", BR.date(p.publishedAt, timeZone: tz), icon: .calendar)
        OInfoRow("Diário", p.journal, icon: .newspaper)
        OInfoRow("Processo", p.processNumber, icon: .gavel, copyable: true)
        OInfoRow("Origem", p.sourceLabel, icon: .inbox)
        if let s = p.search {
            let oab = s.oabNumber.map { "OAB/\(s.oabUf ?? "") \($0)" }
            OInfoRow("Pesquisa", [s.name, oab].compactMap { $0 }.joined(separator: " · "), icon: .search)
        }
        if let created = p.createdAt {
            OInfoRow("Recebida em", BR.dateTime(created, timeZone: tz), icon: .clock)
        }
        if let who = p.treatedByName, let at = p.treatedAt, p.statusValue != .received {
            OInfoRow(p.statusValue == .assigned ? "Concluída por" : "Dispensada por", "\(who) em \(BR.dateTime(at, timeZone: tz))", icon: .userCheck)
        }
    }
}
