import OrvyaKit
import SwiftUI
import UIKit

/// Detalhe da atividade (`ActivityOverlay` do web): tipo, título, data, responsável, envolvidos, local, vínculos,
/// observações, resultado, checklists, subatividades, anexos, comentários com menções e histórico. Concluir, reabrir e
/// cancelar ficam fixos embaixo; editar, duplicar, reagendar, responsável, prioridade, lembrete e excluir no menu.
struct ActivityDetailScreen: View {
    let id: String

    init(id: String) {
        self.id = id
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var state: LoadState<ActivityDetail> = .idle
    @State private var center = ActsActionCenter()
    @State private var directory = ActsDirectory.shared
    @State private var previewer = FilePreviewer()
    @State private var notes = ""
    @State private var notesSeed = ""
    @State private var savingNotes = false

    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        Group {
            switch state {
            case .idle, .loading:
                OLoadingView()
            case let .failed(error):
                OErrorState(error: error) { await load() }
            case let .loaded(d):
                content(d)
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle(navTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarItems }
        .actsActions(center)
        .filePreview(previewer)
        .task {
            let currentId = id
            let close = dismiss
            center.onDeleted = { deleted in if deleted.id == currentId { close() } }
            center.onUpdated = { d in apply(d) }
            await directory.ensure(session)
            if state.value == nil { await load() }
        }
        .onChange(of: ChangeFeed.shared.version(for: .activities)) { _, _ in
            Task { await load() }
        }
    }

    private var navTitle: String {
        guard let d = state.value else { return "Atividade" }
        return d.activity.type.label
    }

    // MARK: Carga

    private func apply(_ d: ActivityDetail) {
        guard d.id == id else { return }
        state = .loaded(d)
        let canEdit = ActsPerms.of(d, session).canEdit
        if notes == notesSeed || !canEdit {
            notes = d.activity.description ?? ""
            notesSeed = notes
        }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            apply(try await ActivitiesService(client: session.client).detail(id: id))
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if state.value == nil || (error as? APIError)?.isNotFound == true { state = .failed(error) }
        }
    }

    // MARK: Conteúdo

    @ViewBuilder
    private func content(_ d: ActivityDetail) -> some View {
        let a = d.activity
        let p = ActsPerms.of(d, session)
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                ActsDetailHeader(activity: a, when: ActsText.when(a, tz).nilIfBlank ?? "Sem data") {
                    quickActions(d, p: p)
                }
                if a.isRecord {
                    OSectionCard("Registro", icon: .fileAlt) {
                        Text(ActsText.plainText(fromHTML: a.description).nilIfBlank ?? "Sem texto")
                            .font(.oBody)
                            .foregroundStyle(Color.oText)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ActsDetailInfo(detail: d, directory: directory, tz: tz)
                ActsDetailLinks(detail: d)
                if !a.isRecord {
                    notesCard(d, canEdit: p.canEdit)
                    resultCard(a)
                    ActsChecklistsCard(activityId: a.id, initial: d.checklists, canEdit: p.canEdit, canToggle: p.canEdit || p.canComplete)
                    if !d.children.isEmpty { ActsChildrenCard(children: d.children, tz: tz) }
                }
                ActsAttachmentsCard(detail: d, canEdit: p.canEdit, previewer: previewer) { await load() }
                if !a.isRecord {
                    ActsCommentsCard(activityId: a.id, canComment: !ActsPerms.readOnly(session))
                }
                NavigationLink {
                    ActsHistoryScreen(activityId: a.id)
                } label: {
                    HStack(spacing: OSpace.md) {
                        IconView(.history, size: 16).foregroundStyle(Color.oTextMuted)
                        Text("Histórico").font(.oCallout).foregroundStyle(Color.oText)
                        Spacer(minLength: 0)
                        OChevron()
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, OSpace.lg)
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("activity.history")
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await load() }
        .accessibilityIdentifier("activity.detail")
    }

    @ViewBuilder
    private func notesCard(_ d: ActivityDetail, canEdit: Bool) -> some View {
        OSectionCard("Observações", icon: .alignLeft) {
            if canEdit {
                TextField("Digite as observações", text: $notes, axis: .vertical)
                    .font(.oCallout)
                    .lineLimit(3...14)
                    .padding(OSpace.md)
                    .background(Color.oField, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                    .accessibilityIdentifier("activity.notes")
                if notes != notesSeed {
                    HStack(spacing: OSpace.sm) {
                        Spacer()
                        OButton("Descartar", variant: .cancel, size: .small) { notes = notesSeed }
                            .disabled(savingNotes)
                        OButton("Salvar", icon: .check, size: .small, isLoading: savingNotes) { Task { await saveNotes(d) } }
                            .accessibilityIdentifier("activity.notes.save")
                    }
                }
            } else if let text = d.activity.description?.nilIfBlank {
                Text(text).font(.oCallout).foregroundStyle(Color.oText).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Sem observações").font(.oCallout).foregroundStyle(Color.oTextMuted)
            }
        }
    }

    @ViewBuilder
    private func resultCard(_ a: Activity) -> some View {
        if !a.isOpen, let result = a.completionResult?.nilIfBlank {
            OSectionCard(a.isCanceled ? "Motivo do cancelamento" : "Resultado", icon: a.isCanceled ? OIcon.timesCircle : OIcon.checkCircle) {
                Text(result).font(.oCallout).foregroundStyle(Color.oText).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                let by = a.completedById.map { directory.name($0) }
                let at = a.completedAt.map { BR.dateTime($0, timeZone: tz) }
                if by != nil || at != nil {
                    Text([by, at].compactMap { $0 }.joined(separator: " · ")).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
            }
        }
    }

    private func saveNotes(_ d: ActivityDetail) async {
        savingNotes = true
        defer { savingNotes = false }
        let svc = ActivitiesService(client: session.client)
        do {
            let saved = try await svc.updateDescription(id: d.id, description: notes.nilIfBlank, version: d.activity.version)
            notesSeed = saved.activity.description ?? ""
            notes = notesSeed
            state = .loaded(saved)
            toasts.success("Observações salvas.")
            ChangeFeed.shared.bump(.activities)
        } catch let e as APIError where e.code == "VERSION_CONFLICT" {
            toasts.error(e.userMessage)
            if let fresh = try? await svc.detail(id: d.id) {
                let typed = notes
                state = .loaded(fresh)
                notesSeed = fresh.activity.description ?? ""
                notes = typed
            }
        } catch {
            toasts.error(error)
        }
    }

    // MARK: Ações

    /// Ações rápidas em círculos abaixo do título (como os detalhes do app de referência): concluir ou reabrir, editar,
    /// reagendar e o lembrete por WhatsApp.
    @ViewBuilder
    private func quickActions(_ d: ActivityDetail, p: ActivityPermissions) -> some View {
        let a = d.activity
        let busy = center.busyIds.contains(a.id)
        let reminder = a.isRecord ? nil : ActsReminder.whatsappURL(d, directory: directory, tz: tz)
        let showsComplete = p.canComplete && !a.isRecord
        let showsReschedule = p.canEdit && !a.isRecord && a.isOpen
        if showsComplete || p.canEdit || reminder != nil {
            HStack(alignment: .top, spacing: OSpace.sm) {
                if showsComplete {
                    ActsQuickAction(title: a.isOpen ? "Concluir" : "Reabrir", icon: a.isOpen ? OIcon.check : OIcon.undo, isBusy: busy) {
                        center.toggleCompletion(a)
                    }
                    .disabled(busy)
                    .accessibilityIdentifier(a.isOpen ? "activity.complete" : "activity.reopen")
                }
                if p.canEdit {
                    ActsQuickAction(title: "Editar", icon: .penToSquare) { center.edit(a) }
                        .accessibilityIdentifier("activity.edit")
                }
                if showsReschedule {
                    ActsQuickAction(title: "Reagendar", icon: .calendarAlt) { center.reschedule(a) }
                        .disabled(busy)
                        .accessibilityIdentifier("activity.reschedule")
                }
                if let reminder {
                    ActsQuickAction(title: "Lembrete", icon: .whatsapp) { openURL(reminder) }
                        .accessibilityLabel("Lembrete por WhatsApp")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, OSpace.xs)
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        if let d = state.value {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if Badges.shared.assistantVisible {
                    Button {
                        router.push(.assistantChat(id: nil, draft: .activity(id: d.activity.id, title: d.activity.title)))
                    } label: {
                        IconView(.captain, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Perguntar ao Assistente")
                    .accessibilityIdentifier("activity.assistant")
                }
                actionsMenu(d)
            }
        }
    }

    @ViewBuilder
    private func actionsMenu(_ d: ActivityDetail) -> some View {
        let a = d.activity
        let p = ActsPerms.of(d, session)
        let canDuplicate = !a.isRecord && !ActsPerms.readOnly(session) && session.member?.canCreateActivity(a.type) == true
        Menu {
            if p.canEdit {
                Button { center.edit(a) } label: { Label("Editar", icon: .edit) }
                    .accessibilityIdentifier("activity.menu.edit")
            }
            if canDuplicate {
                Button { center.duplicate(a) } label: { Label("Duplicar", icon: .clone) }
            }
            if p.canEdit, !a.isRecord {
                if a.isOpen {
                    Button { center.reschedule(a) } label: { Label("Reagendar", icon: .calendarAlt) }
                }
                Button { center.changeResponsible(a) } label: { Label("Alterar responsável", icon: .userEdit) }
                Menu {
                    ForEach(ActivityPriority.levels, id: \.self) { level in
                        Button {
                            Task { await center.setPriority(a, level, client: session.client, toasts: toasts) }
                        } label: {
                            if level == a.priority { Label(ActivityPriority.label(level), icon: .check) } else { Text(ActivityPriority.label(level)) }
                        }
                    }
                } label: { Label("Prioridade", icon: .flag) }
            }
            if !a.isRecord, let url = ActsReminder.whatsappURL(d, directory: directory, tz: tz) {
                Button { openURL(url) } label: { Label("Lembrete por WhatsApp", icon: .whatsapp) }
            }
            Button {
                UIPasteboard.general.string = a.title
                toasts.success("Título copiado.")
            } label: { Label("Copiar título", icon: .copy) }
            if p.canComplete, !a.isRecord, a.isOpen {
                Divider()
                Button(role: .destructive) { center.cancel(a) } label: { Label("Cancelar \(a.type.noun)", icon: .timesCircle) }
                    .disabled(center.busyIds.contains(a.id))
                    .accessibilityIdentifier("activity.cancel")
            }
            if p.canDelete {
                Divider()
                Button(role: .destructive) { center.delete(a) } label: { Label("Excluir", icon: .trashAlt) }
                    .accessibilityIdentifier("activity.menu.delete")
            }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Mais ações")
        .accessibilityIdentifier("activity.menu")
    }
}

// MARK: - Cabeçalho

private struct ActsDetailHeader<Actions: View>: View {
    let activity: Activity
    let when: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        let a = activity
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: 6) {
                ActsTypeBadge(type: a.type)
                if !a.isRecord {
                    OBadge(ActsText.statusLabel(a), tone: ActsText.statusTone(a))
                }
                if a.isRecurring { OBadge("Recorrente", tone: .neutral, icon: .`repeat`) }
                ActsPriorityFlag(value: a.isRecord ? 0 : a.priority)
            }
            Text(a.title)
                .font(.oTitle)
                .foregroundStyle(a.isOpen || a.isRecord ? Color.oText : Color.oTextMuted)
                .strikethrough(a.isDone)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("activity.title")
            HStack(spacing: 6) {
                IconView(.calendarAlt, size: 16)
                Text(when)
            }
            .font(.oSubheadline)
            .foregroundStyle(a.isLate ? Color.oDanger : Color.oTextMuted)
            actions()
        }
        .oCard()
    }
}

/// Ação rápida do cabeçalho: círculo branco de 44 pt com contorno, ícone e o rótulo embaixo.
private struct ActsQuickAction: View {
    let title: String
    let icon: OIcon
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Color.oSurface)
                    Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1)
                    if isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        IconView(icon, size: 20).foregroundStyle(Color.oText)
                    }
                }
                .frame(width: 44, height: 44)
                Text(title)
                    .font(.oCaption)
                    .foregroundStyle(Color.oText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - Dados

private struct ActsDetailInfo: View {
    let detail: ActivityDetail
    let directory: ActsDirectory
    let tz: TimeZone

    private struct Row: Identifiable {
        var id: String { label }
        let label: String
        let value: String
        let icon: OIcon
    }

    var body: some View {
        let a = detail.activity
        OSectionCard("Detalhes", icon: .infoCircle) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                ForEach(Array(rows(a).enumerated()), id: \.element.id) { index, row in
                    if index > 0 { ODivider() }
                    OInfoRow(row.label, row.value, icon: row.icon)
                }
                if let link = a.meetingUrl?.nilIfBlank, let url = URL(string: link) {
                    ODivider()
                    Link(destination: url) {
                        HStack(alignment: .top, spacing: OSpace.md) {
                            IconView(.webTraffic, size: 16).foregroundStyle(Color.oTextMuted).padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.type == .hearing ? "Link da audiência" : "Sala virtual").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                                Text("Acessar sala virtual").font(.oCalloutMedium).foregroundStyle(Color.oPrimaryText)
                            }
                            Spacer(minLength: 0)
                            IconView(.externalLink, size: 16).foregroundStyle(Color.oPrimaryText)
                        }
                    }
                    .accessibilityIdentifier("activity.meeting")
                }
            }
        }
    }

    private func rows(_ a: Activity) -> [Row] {
        var out: [Row] = []
        func add(_ label: String, _ value: String?, _ icon: OIcon) {
            if let value = value?.nilIfBlank { out.append(Row(label: label, value: value, icon: icon)) }
        }
        add("Responsável", directory.responsibleName(a), a.responsibleTeamId != nil ? OIcon.users : OIcon.user)
        if a.isRecord {
            add("Registrado por", directory.name(a.createdById), .userEdit)
            add("Registrado em", BR.dateTime(a.createdAt, timeZone: tz), .clock)
            return out
        }
        add("Prioridade", ActivityPriority.text(a.priority), .flag)
        add("Situação", ActsText.statusLabel(a), .infoCircle)
        if !a.participantIds.isEmpty {
            add("Envolvidos", a.participantIds.map { directory.name($0) }.joined(separator: ", "), .users)
        }
        add("Modalidade", a.modality.map { ActivityModality.label($0) }, .desktop)
        add("Local", a.location, .mapMarkerAlt)
        add("Fórum", [a.courthouse, a.courtRoom].compactMap { $0?.nilIfBlank }.joined(separator: " — "), .landmark)
        add("Aviso", ActsText.alert(a), .bell)
        add("Recorrência", ActsText.recurrence(a), .`repeat`)
        if !a.externalEmails.isEmpty { add("Resumo enviado a", a.externalEmails.joined(separator: ", "), .envelope) }
        add("Criado por", "\(directory.name(a.createdById)) em \(BR.dateTime(a.createdAt, timeZone: tz))", .userEdit)
        if let at = a.completedAt {
            let who = a.completedById.map { directory.name($0) }
            add(a.isCanceled ? "Cancelada" : "Concluída", [who, BR.dateTime(at, timeZone: tz)].compactMap { $0 }.joined(separator: " em "), .checkCircle)
        }
        return out
    }
}

/// Processo, atendimento, atividade principal e publicação de origem.
private struct ActsDetailLinks: View {
    let detail: ActivityDetail

    private struct LinkItem: Identifiable {
        let id: String
        let label: String
        let title: String
        let subtitle: String?
        let icon: OIcon
        let route: AppRoute
    }

    var body: some View {
        let items = links
        if !items.isEmpty {
            OSectionCard("Vínculos", icon: .link) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { ODivider() }
                        NavigationLink(value: item.route) {
                            HStack(spacing: OSpace.md) {
                                IconTile(icon: item.icon, tone: .primary, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                                    Text(item.title).font(.oCalloutMedium).foregroundStyle(Color.oPrimaryText).lineLimit(2)
                                    if let subtitle = item.subtitle { Text(subtitle).font(.oCaption).foregroundStyle(Color.oTextMuted) }
                                }
                                Spacer(minLength: 0)
                                OChevron()
                            }
                            .padding(.vertical, OSpace.sm)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var links: [LinkItem] {
        let a = detail.activity
        var out: [LinkItem] = []
        let cnj = detail.matterDetail?.cnjNumber ?? a.matter?.cnjNumber
        for b in detail.breadcrumbs {
            switch b.type {
            case "LAWSUIT", "CASE":
                out.append(LinkItem(id: "m-\(b.id)", label: b.type == "CASE" ? "Caso" : "Processo", title: b.title,
                                    subtitle: cnj.map { BR.cnj($0) }, icon: .folder, route: .matter(id: b.id)))
            case "CONSULTATION":
                out.append(LinkItem(id: "c-\(b.id)", label: "Atendimento", title: b.title, subtitle: nil, icon: .userSound,
                                    route: .consultation(id: b.id)))
            default:
                let label = ActivityType(rawValue: b.type).map { "\($0.label) principal" } ?? "Atividade principal"
                out.append(LinkItem(id: "a-\(b.id)", label: label, title: b.title, subtitle: nil, icon: .checkSquare,
                                    route: .activity(id: b.id)))
            }
        }
        if detail.breadcrumbs.isEmpty {
            if let m = a.matter {
                out.append(LinkItem(id: "m-\(m.id)", label: m.type == "CASE" ? "Caso" : "Processo", title: m.title,
                                    subtitle: m.cnjNumber.map { BR.cnj($0) }, icon: .folder, route: .matter(id: m.id)))
            }
            if let c = a.consultation {
                out.append(LinkItem(id: "c-\(c.id)", label: "Atendimento", title: c.subject, subtitle: nil, icon: .userSound,
                                    route: .consultation(id: c.id)))
            }
        }
        if let pub = a.sourcePublicationId {
            out.append(LinkItem(id: "p-\(pub)", label: "Origem", title: "Publicação de origem", subtitle: nil, icon: .bullhorn,
                                route: .publication(id: pub)))
        }
        return out
    }
}

// MARK: - Subatividades

private struct ActsChildrenCard: View {
    let children: [Activity]
    let tz: TimeZone

    var body: some View {
        OSectionCard("Subatividades", icon: .listOl, trailing: { OCounter(value: children.count) }) {
            VStack(spacing: 0) {
                ForEach(Array(children.enumerated()), id: \.element.id) { index, c in
                    if index > 0 { ODivider() }
                    NavigationLink(value: AppRoute.activity(id: c.id)) {
                        HStack(spacing: OSpace.md) {
                            ODot(color: ActsStyle.color(c.type), size: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title).font(.oCallout).foregroundStyle(c.isOpen ? Color.oText : Color.oTextMuted)
                                    .strikethrough(!c.isOpen).lineLimit(2)
                                Text([c.type.label, ActsText.when(c, tz).nilIfBlank, ActsText.statusLabel(c)].compactMap { $0 }.joined(separator: " · "))
                                    .font(.oFootnote).foregroundStyle(c.isLate ? Color.oDanger : Color.oTextMuted)
                            }
                            Spacer(minLength: 0)
                            OChevron()
                        }
                        .padding(.vertical, OSpace.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Anexos

private struct ActsAttachmentsCard: View {
    let detail: ActivityDetail
    let canEdit: Bool
    let previewer: FilePreviewer
    let reload: () async -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var newFiles: [PickedFile] = []
    @State private var uploading = false
    @State private var removing: ActivityAttachment?

    var body: some View {
        let list = detail.attachments
        OSectionCard("Anexos", icon: .paperclip, trailing: { OCounter(value: list.count) }) {
            if list.isEmpty && !canEdit {
                Text("Nenhum anexo").font(.oCallout).foregroundStyle(Color.oTextMuted)
            }
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, att in
                    if index > 0 { ODivider() }
                    row(att)
                }
            }
            if canEdit {
                if uploading {
                    HStack(spacing: OSpace.sm) {
                        ProgressView()
                        Text("Enviando…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    }
                } else {
                    AttachmentPicker(files: $newFiles, label: "Adicionar anexos")
                }
            }
        }
        .onChange(of: newFiles) { _, files in
            guard !files.isEmpty else { return }
            Task { await upload(files) }
        }
        .confirmationDialog("Excluir o anexo?", isPresented: isPresent($removing), titleVisibility: .visible, presenting: removing) { att in
            Button("Excluir", role: .destructive) { Task { await remove(att) } }
            Button("Cancelar", role: .cancel) {}
        } message: { att in
            Text(att.fileName)
        }
    }

    private func row(_ att: ActivityAttachment) -> some View {
        HStack(spacing: OSpace.md) {
            Button {
                let svc = ActivitiesService(client: session.client)
                let activityId = detail.id
                Task { await previewer.open({ try await svc.downloadAttachment(activityId: activityId, attachment: att) }, toasts: toasts) }
            } label: {
                HStack(spacing: OSpace.md) {
                    IconView(icon(att), size: 16).foregroundStyle(Color.oTextMuted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(att.fileName).font(.oCallout).foregroundStyle(Color.oText).lineLimit(2).truncationMode(.middle)
                        Text(meta(att)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                    }
                    Spacer(minLength: 0)
                    IconView(.download, size: 16).foregroundStyle(Color.oPrimaryText)
                }
                .padding(.vertical, OSpace.sm)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Abrir \(att.fileName)")
            if canEdit {
                Button { removing = att } label: {
                    IconView(.trashAlt, size: 20).foregroundStyle(Color.oTextMuted).frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Excluir \(att.fileName)")
            }
        }
    }

    private func icon(_ att: ActivityAttachment) -> OIcon {
        let mime = att.mimeType ?? ""
        if mime == "application/pdf" { return .filePdf }
        if mime.hasPrefix("image/") { return .fileImage }
        if mime.contains("word") { return .fileWord }
        if mime.contains("sheet") || mime.contains("excel") { return .fileExcel }
        return .fileAlt
    }

    private func meta(_ att: ActivityAttachment) -> String {
        let tz = session.me?.timeZone ?? .current
        return [att.sizeBytes.map { BR.fileSize($0) }, att.createdAt.map { BR.dateTime($0, timeZone: tz) }].compactMap { $0 }.joined(separator: " · ")
    }

    private func upload(_ files: [PickedFile]) async {
        uploading = true
        defer {
            uploading = false
            newFiles = []
        }
        let uploads = files.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) }
        do {
            _ = try await ActivitiesService(client: session.client).uploadAttachments(id: detail.id, files: uploads)
            toasts.success(files.count > 1 ? "Anexos enviados." : "Anexo enviado.")
            await reload()
        } catch {
            toasts.error(error)
        }
    }

    private func remove(_ att: ActivityAttachment) async {
        do {
            _ = try await ActivitiesService(client: session.client).deleteAttachment(activityId: detail.id, attachmentId: att.id)
            toasts.success("Anexo excluído.")
            await reload()
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Checklists

private struct ActsChecklistsCard: View {
    let activityId: String
    let initial: [ActivityChecklist]
    let canEdit: Bool
    let canToggle: Bool

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var lists: [ActivityChecklist]
    @State private var drafts: [String: String] = [:]
    @State private var addingChecklist = false
    @State private var newTitle = ""
    @State private var deleting: ActivityChecklist?
    @State private var busy = false

    init(activityId: String, initial: [ActivityChecklist], canEdit: Bool, canToggle: Bool) {
        self.activityId = activityId
        self.initial = initial
        self.canEdit = canEdit
        self.canToggle = canToggle
        _lists = State(initialValue: initial)
    }

    var body: some View {
        Group {
            if !lists.isEmpty || canEdit { card }
        }
        .onChange(of: initial) { _, value in lists = value }
    }

    private var card: some View {
        OSectionCard("Checklists", icon: .tasks, trailing: { trailing }) {
            if lists.isEmpty {
                Text("Divida a atividade em etapas com uma checklist.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            ForEach(lists) { list in
                checklist(list)
            }
        }
        .disabled(busy)
        .alert("Nova checklist", isPresented: $addingChecklist) {
            TextField("Título", text: $newTitle)
            Button("Adicionar") { Task { await addChecklist() } }
            Button("Cancelar", role: .cancel) { newTitle = "" }
        }
        .confirmationDialog("Excluir a checklist?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { list in
            Button("Excluir", role: .destructive) { Task { await deleteChecklist(list) } }
            Button("Cancelar", role: .cancel) {}
        } message: { list in
            Text(list.title)
        }
    }

    @ViewBuilder private var trailing: some View {
        if canEdit {
            OTextLink("Adicionar", icon: .plus) {
                newTitle = ""
                addingChecklist = true
            }
            .font(.oFootnoteMedium)
            .accessibilityIdentifier("activity.checklist.add")
        }
    }

    private func checklist(_ list: ActivityChecklist) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                Text(list.title).font(.oCalloutMedium).foregroundStyle(Color.oText)
                Text("\(list.doneCount)/\(list.items.count)").font(.oCaption).foregroundStyle(Color.oTextMuted).monospacedDigit()
                Spacer(minLength: 0)
                if canEdit {
                    Button { deleting = list } label: {
                        IconView(.trashAlt, size: 20).foregroundStyle(Color.oTextMuted).frame(width: 32, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Excluir checklist \(list.title)")
                }
            }
            if !list.items.isEmpty {
                OProgressBar(value: Double(list.doneCount) / Double(max(1, list.items.count)), tone: .success)
            }
            ForEach(list.items) { item in
                itemRow(list, item)
            }
            if canEdit {
                HStack(spacing: OSpace.sm) {
                    TextField("Novo item", text: draftBinding(list.id))
                        .font(.oCallout)
                        .submitLabel(.done)
                        .onSubmit { Task { await addItem(list) } }
                        .padding(.horizontal, OSpace.md)
                        .frame(minHeight: 40)
                        .background(Color.oField, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                    OIconButton(.plus, label: "Adicionar item", size: 20, tint: .oPrimary) { Task { await addItem(list) } }
                        .disabled((drafts[list.id] ?? "").nilIfBlank == nil)
                }
            }
        }
        .padding(.vertical, OSpace.xs)
    }

    private func itemRow(_ list: ActivityChecklist, _ item: ActivityChecklistItem) -> some View {
        HStack(spacing: OSpace.sm) {
            Button { Task { await toggle(list, item) } } label: {
                HStack(spacing: OSpace.sm) {
                    IconView(item.done ? OIcon.checkSquare : OIcon.square, size: 16)
                        .foregroundStyle(item.done ? Color.oSuccess : Color.oTextMuted)
                    Text(item.text)
                        .font(.oCallout)
                        .foregroundStyle(item.done ? Color.oTextMuted : Color.oText)
                        .strikethrough(item.done)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canToggle)
            .accessibilityAddTraits(item.done ? .isSelected : [])
            if canEdit {
                Button { Task { await removeItem(list, item) } } label: {
                    IconView(.times, size: 20).foregroundStyle(Color.oTextMuted).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remover \(item.text)")
            }
        }
    }

    private func draftBinding(_ id: String) -> Binding<String> {
        Binding(get: { drafts[id] ?? "" }, set: { drafts[id] = $0 })
    }

    private func replace(_ updated: ActivityChecklist) {
        if let i = lists.firstIndex(where: { $0.id == updated.id }) { lists[i] = updated } else { lists.append(updated) }
    }

    private func perform(_ action: (ActivitiesService) async throws -> Void) async {
        busy = true
        defer { busy = false }
        do {
            try await action(ActivitiesService(client: session.client))
        } catch {
            toasts.error(error)
        }
    }

    private func toggle(_ list: ActivityChecklist, _ item: ActivityChecklistItem) async {
        let activity = activityId
        await perform { svc in
            let updated = try await svc.toggleChecklistItem(activityId: activity, checklistId: list.id, itemId: item.id, done: !item.done)
            replace(updated)
        }
    }

    private func addItem(_ list: ActivityChecklist) async {
        guard let text = (drafts[list.id] ?? "").nilIfBlank else { return }
        let activity = activityId
        await perform { svc in
            let updated = try await svc.updateChecklist(activityId: activity, checklistId: list.id, title: list.title,
                                                        items: list.items + [ActivityChecklistItem(text: text)])
            replace(updated)
            drafts[list.id] = ""
        }
    }

    private func removeItem(_ list: ActivityChecklist, _ item: ActivityChecklistItem) async {
        let activity = activityId
        await perform { svc in
            let updated = try await svc.updateChecklist(activityId: activity, checklistId: list.id, title: list.title,
                                                        items: list.items.filter { $0.id != item.id })
            replace(updated)
        }
    }

    private func addChecklist() async {
        guard let title = newTitle.nilIfBlank else { return }
        let activity = activityId
        await perform { svc in
            let created = try await svc.addChecklist(activityId: activity, title: title)
            replace(created)
            newTitle = ""
        }
    }

    private func deleteChecklist(_ list: ActivityChecklist) async {
        let activity = activityId
        await perform { svc in
            try await svc.deleteChecklist(activityId: activity, checklistId: list.id)
            lists.removeAll { $0.id == list.id }
            toasts.success("Checklist excluída.")
        }
    }
}

// MARK: - Comentários

private struct ActsCommentsCard: View {
    let activityId: String
    let canComment: Bool

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var comments: [ActivityComment] = []
    @State private var loaded = false
    @State private var error: Error?
    @State private var text = ""
    @State private var mentioned: [String: String] = [:]
    @State private var sending = false
    @State private var directory = ActsDirectory.shared

    var body: some View {
        OSectionCard("Comentários", icon: .comments, trailing: { OCounter(value: comments.count) }) {
            if !loaded {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if let error, comments.isEmpty {
                ActsInlineError(error: error) { await load() }
            } else if comments.isEmpty {
                Text("Nenhum comentário ainda.").font(.oCallout).foregroundStyle(Color.oTextMuted)
            }
            VStack(alignment: .leading, spacing: OSpace.md) {
                ForEach(comments) { c in commentRow(c) }
            }
            if canComment { composer }
        }
        .task { await load() }
    }

    private func commentRow(_ c: ActivityComment) -> some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            OAvatar(name: c.authorName ?? "Usuário", size: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(c.authorName ?? "Usuário").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    Text(BR.relative(c.createdAt)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                }
                Text(highlighted(c))
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// Destaca as menções ("@Nome") em azul.
    private func highlighted(_ c: ActivityComment) -> AttributedString {
        var s = AttributedString(c.text)
        for id in c.mentions {
            let name = "@" + directory.name(id)
            if let range = s.range(of: name) {
                s[range].foregroundColor = Color.oPrimaryText
            }
        }
        return s
    }

    private var mentionQuery: String? {
        guard let last = text.split(separator: " ", omittingEmptySubsequences: false).last, last.hasPrefix("@") else { return nil }
        return String(last.dropFirst()).lowercased()
    }

    @ViewBuilder private var composer: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            if let q = mentionQuery {
                let matches = directory.activeMembers.filter { q.isEmpty || $0.name.lowercased().contains(q) }.prefix(8)
                if !matches.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: OSpace.sm) {
                            ForEach(Array(matches)) { m in
                                OChip(title: m.name, icon: .user) { completeMention(m) }
                            }
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: OSpace.sm) {
                Menu {
                    ForEach(directory.activeMembers) { m in
                        Button(m.name) { insertMention(m) }
                    }
                } label: {
                    IconView(.userTag, size: 20).foregroundStyle(Color.oText).frame(width: 36, height: 40).contentShape(Rectangle())
                }
                .accessibilityLabel("Mencionar pessoa")
                TextField("Escreva um comentário… Use @ para mencionar", text: $text, axis: .vertical)
                    .font(.oCallout)
                    .lineLimit(1...6)
                    .padding(.horizontal, OSpace.md)
                    .padding(.vertical, 10)
                    .background(Color.oField, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                    .accessibilityIdentifier("activity.comment.text")
                Button { Task { await send() } } label: {
                    Group {
                        if sending {
                            ProgressView().tint(Color.oOnPrimary)
                        } else {
                            IconView(.paperPlane, size: 20).foregroundStyle(Color.oOnPrimary)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.oPrimary))
                }
                .buttonStyle(.plain)
                .disabled(text.nilIfBlank == nil || sending)
                .opacity(text.nilIfBlank == nil ? 0.45 : 1)
                .accessibilityLabel("Enviar comentário")
                .accessibilityIdentifier("activity.comment.send")
            }
        }
        .padding(.top, OSpace.xs)
        .task { await directory.ensure(session) }
    }

    private func insertMention(_ m: MemberLookup) {
        if !text.isEmpty, !text.hasSuffix(" "), !text.hasSuffix("\n") { text += " " }
        text += "@\(m.name) "
        mentioned[m.userId] = m.name
    }

    private func completeMention(_ m: MemberLookup) {
        guard let last = text.split(separator: " ", omittingEmptySubsequences: false).last else { return }
        text = String(text.dropLast(last.count)) + "@\(m.name) "
        mentioned[m.userId] = m.name
    }

    private func load() async {
        do {
            comments = try await ActivitiesService(client: session.client).comments(activityId: activityId)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func send() async {
        guard let body = text.nilIfBlank else { return }
        let ids = mentioned.filter { body.contains("@\($0.value)") }.map(\.key)
        sending = true
        defer { sending = false }
        do {
            let created = try await ActivitiesService(client: session.client).addComment(activityId: activityId, text: body, mentions: ids)
            comments.append(created)
            text = ""
            mentioned = [:]
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Lembrete por WhatsApp

/// Lembrete montado no aparelho, como `reminder.ts` do web; o WhatsApp abre e a pessoa escolhe a conversa.
@MainActor
enum ActsReminder {
    private static let pairs: [(String, String)] = [
        ("Autor", "Réu"), ("Acusante", "Acusado"), ("Agravante", "Agravado"), ("Apelante", "Apelado"), ("Embargante", "Embargado"),
        ("Exequente", "Executado"), ("Impetrante", "Impetrado"), ("Impugnante", "Impugnado"), ("Reclamante", "Reclamado"),
        ("Recorrente", "Recorrido"), ("Requerente", "Requerido"), ("Suscitante", "Suscitado"), ("Notificante", "Notificado"),
        ("Representante", "Representado"), ("Opoente", "Oposto"), ("Ofendido", "Ofensor"),
    ]

    private static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: BR.locale)
    }

    /// `true` polo ativo, `false` passivo, `nil` outros.
    private static func pole(_ roleName: String?) -> Bool? {
        let r = normalize(roleName ?? "")
        let active = Set((pairs.map(\.0) + ["Autora", "Polo Ativo"]).map(normalize))
        let passive = Set((pairs.map(\.1) + ["Ré", "Requerida", "Reclamada", "Executada", "Recorrida", "Apelada", "Polo Passivo"]).map(normalize))
        if active.contains(r) { return true }
        if passive.contains(r) { return false }
        return nil
    }

    static func message(_ d: ActivityDetail, directory: ActsDirectory, tz: TimeZone) -> String {
        let a = d.activity
        var lines = ["*Lembrete*", "", "\(a.type.label): \(a.title)"]
        let day = a.startAt.map { LocalDate($0, timeZone: tz) } ?? a.dueDate
        if let day { lines.append("Data: \(BR.date(day))") }
        if a.allDay {
            lines.append("Horário: Dia inteiro")
        } else if a.hasScheduledTime, let start = a.startAt {
            let until = a.endAt.map { " às " + BR.time($0, timeZone: tz) } ?? ""
            lines.append("Horário: \(BR.time(start, timeZone: tz))\(until)")
        }
        if let m = d.matterDetail {
            if let cnj = m.cnjNumber { lines.append("Processo: \(BR.cnj(cnj))") }
            let parties = m.parties ?? []
            let act = parties.filter { pole($0.roleName) == true }.map(\.contactName).joined(separator: ", ")
            let pas = parties.filter { pole($0.roleName) == false }.map(\.contactName).joined(separator: ", ")
            if !act.isEmpty || !pas.isEmpty {
                lines += ["", "Partes:"]
                if !act.isEmpty { lines.append("Polo ativo: \(act)") }
                if !act.isEmpty && !pas.isEmpty { lines.append("X") }
                if !pas.isEmpty { lines.append("Polo passivo: \(pas)") }
            } else {
                lines.append("Processo/caso: \(m.title)")
            }
        }
        if let c = a.consultation { lines.append("Atendimento: \(c.subject)") }
        if let m = a.modality { lines.append("Modalidade: \(ActivityModality.label(m))") }
        if let l = a.location?.nilIfBlank { lines.append("Local: \(l)") }
        let court = [a.courthouse, a.courtRoom].compactMap { $0?.nilIfBlank }.joined(separator: " — ")
        if !court.isEmpty { lines.append("Fórum/sala: \(court)") }
        if let url = a.meetingUrl?.nilIfBlank {
            lines += ["", "\(a.type == .hearing ? "Link da audiência" : "Link da reunião"): \(url)"]
        }
        if let desc = a.description?.nilIfBlank {
            lines += ["", "Observações:\n\(desc)"]
        }
        return lines.joined(separator: "\n")
    }

    static func whatsappURL(_ d: ActivityDetail, directory: ActsDirectory, tz: TimeZone) -> URL? {
        var comps = URLComponents(string: "https://wa.me/")
        comps?.queryItems = [URLQueryItem(name: "text", value: message(d, directory: directory, tz: tz))]
        return comps?.url
    }
}
