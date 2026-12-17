import OrvyaKit
import SwiftUI

// Sugestões de audiência das notificações (HearingSuggestions.tsx do web): a ficha com o resumo e os polegares, e a
// revisão para cancelar, escolher entre várias audiências ou só consultar.

/// Ficha da sugestão: "Criar audiência · 10/12/2026 · 14:00 · Virtual", tracejada quando pede conferência, com os votos
/// "correta" e "incorreta" ao lado.
struct AlertsHearingChip: View {
    let suggestion: HearingSuggestion
    let busy: Bool
    let onOpen: () -> Void
    let onVote: (Bool) -> Void

    init(suggestion: HearingSuggestion, busy: Bool, onOpen: @escaping () -> Void, onVote: @escaping (Bool) -> Void) {
        self.suggestion = suggestion
        self.busy = busy
        self.onOpen = onOpen
        self.onVote = onVote
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 6) {
                    IconView(.calendarCheck, size: 12)
                    Text(suggestion.summary)
                        .font(.oFootnoteMedium)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(Color.oPrimaryText)
                .padding(.leading, 10)
                .padding(.trailing, 6)
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Sugestão: \(suggestion.summary)")
            .accessibilityHint(suggestion.isLowConfidence ? "Sugestão com baixa confiança: confira a data no andamento." : "Abre a sugestão de audiência")
            .accessibilityIdentifier("alerts.suggestion.\(suggestion.movementId)")
            Rectangle().fill(Color.oPrimary.opacity(0.3)).frame(width: 1, height: 18)
            voteButton(up: true)
            voteButton(up: false)
        }
        .background(Capsule().fill(Color.oSurface))
        .overlay(
            Capsule().strokeBorder(Color.oPrimary.opacity(0.55),
                                   style: StrokeStyle(lineWidth: 1, dash: suggestion.isLowConfidence ? [4, 3] : []))
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private func voteButton(up: Bool) -> some View {
        let selected = suggestion.feedback == (up ? "UP" : "DOWN")
        return Button {
            onVote(up)
        } label: {
            IconView(up ? .thumbsUp : .thumbsDown, size: 12)
                .foregroundStyle(selected ? Color.oPrimaryText : Color.oTextMuted)
                .frame(width: 30, height: 34)
                .background {
                    if selected { Circle().fill(Color.oPrimary.opacity(0.15)).frame(width: 26, height: 26) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(busy)
        .accessibilityLabel(up ? "Sugestão correta" : "Sugestão incorreta")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Revisar sugestão de audiência: os dados extraídos do andamento, a audiência ativa (para redesignar ou cancelar) e a
/// ação — revisar a atividade no formulário ou confirmar o cancelamento.
struct AlertsHearingReviewSheet: View {
    let alert: AlertItem
    let suggestion: HearingSuggestion
    let readOnly: Bool
    let activities: ActivitiesService
    let alerts: AlertsService
    let onReviewForm: (String?) -> Void
    let onDone: () async -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var activityId = ""
    @State private var saving = false

    init(alert: AlertItem, suggestion: HearingSuggestion, readOnly: Bool, activities: ActivitiesService, alerts: AlertsService,
         onReviewForm: @escaping (String?) -> Void, onDone: @escaping () async -> Void) {
        self.alert = alert
        self.suggestion = suggestion
        self.readOnly = readOnly
        self.activities = activities
        self.alerts = alerts
        self.onReviewForm = onReviewForm
        self.onDone = onDone
        let candidates = suggestion.activities.filter(\.canApply)
        _activityId = State(initialValue: candidates.count == 1 ? candidates[0].id : "")
    }

    private var timeZone: TimeZone { session.me?.timeZone ?? .current }
    private var candidates: [HearingSuggestion.Candidate] { suggestion.activities.filter(\.canApply) }
    private var isCancel: Bool { suggestion.action == "CANCEL" }
    private var canAct: Bool {
        suggestion.canApply && !readOnly && session.member?.canCreateActivity(.hearing) != false
    }
    private var canApply: Bool {
        canAct && (suggestion.action == "CREATE" || !activityId.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(suggestion.eventLabel)
                            .font(.oTitle)
                            .foregroundStyle(Color.oText)
                            .fixedSize(horizontal: false, vertical: true)
                        if let matter = alert.matter {
                            Text(matter.title).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                        }
                    }
                    .oCard()
                    details
                    if let excerpt = suggestion.excerpt?.nilIfBlank {
                        OSectionCard("Andamento", icon: .fileAlt) {
                            Text(excerpt)
                                .font(.oFootnote)
                                .foregroundStyle(Color.oText)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if suggestion.event == "RESCHEDULED" && suggestion.action == "CREATE" {
                        OBanner("Não há audiência ativa neste processo: a sugestão é criar uma nova.", tone: .primary)
                    }
                    if suggestion.action != "CREATE" {
                        OSelectField("Audiência ativa", selection: $activityId, options: candidateOptions,
                                     placeholder: "Selecione a audiência")
                            .accessibilityIdentifier("alerts.suggestion.activity")
                    }
                    if !canAct {
                        OBanner("Seu acesso permite consultar esta sugestão.", tone: .neutral)
                    }
                }
                .padding(OSpace.page)
                .oReadableWidth(640)
            }
            .oScreenBackground()
            .disabled(saving)
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .navigationTitle("Revisar sugestão de audiência")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }
                        .disabled(saving)
                        .accessibilityIdentifier("alerts.suggestion.close")
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private var details: some View {
        ORowGroup {
            OInfoRow("Tipo", suggestion.title)
                .padding(.vertical, OSpace.md)
            ODivider()
            OInfoRow("Data", suggestion.date.map { BR.date($0) } ?? "Não identificada")
                .padding(.vertical, OSpace.md)
            ODivider()
            OInfoRow("Horário", suggestion.time ?? "Não identificado")
                .padding(.vertical, OSpace.md)
            if let modality = suggestion.modality {
                ODivider()
                OInfoRow("Modalidade", ActivityModality.label(modality))
                    .padding(.vertical, OSpace.md)
            }
            if let location = suggestion.location?.nilIfBlank {
                ODivider()
                OInfoRow("Local", location).padding(.vertical, OSpace.md)
            }
            if let courthouse = suggestion.courthouse?.nilIfBlank {
                ODivider()
                OInfoRow("Fórum", courthouse).padding(.vertical, OSpace.md)
            }
            if let room = suggestion.courtRoom?.nilIfBlank {
                ODivider()
                OInfoRow("Sala", room).padding(.vertical, OSpace.md)
            }
            if let url = suggestion.meetingUrl?.nilIfBlank {
                ODivider()
                OInfoRow("Link", url, copyable: true).padding(.vertical, OSpace.md)
            }
        }
    }

    private var candidateOptions: [(String, String)] {
        candidates.map { (candidate: HearingSuggestion.Candidate) -> (String, String) in
            let when = candidate.startAt.map { " · " + BR.dateTime($0, timeZone: timeZone) } ?? ""
            return (candidate.id, candidate.title + when)
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            OButton(isCancel ? "Confirmar cancelamento" : "Revisar atividade",
                    icon: isCancel ? .timesCircle : .calendarCheck,
                    variant: isCancel ? .danger : .primary,
                    fullWidth: true,
                    isLoading: saving) {
                Task { await apply() }
            }
            .disabled(!canApply)
            .padding(OSpace.page)
            .accessibilityIdentifier("alerts.suggestion.confirm")
        }
        .background(Color.oCanvas.ignoresSafeArea(edges: .bottom))
    }

    private func apply() async {
        guard canApply, !saving else { return }
        if !isCancel {
            onReviewForm(activityId.nilIfBlank)
            return
        }
        saving = true
        defer { saving = false }
        var canceled = false
        do {
            _ = try await activities.cancel(id: activityId, reason: nil, sourceMovementId: suggestion.movementId)
            canceled = true
            try await alerts.markSuggestionHandled(alertId: alert.id, movementId: suggestion.movementId)
            ChangeFeed.shared.bump(.activities)
            toasts.success("Audiência cancelada.")
            await onDone()
            dismiss()
        } catch {
            if canceled {
                // Cancelada, mas a sugestão não saiu do aviso: resultado parcial.
                ChangeFeed.shared.bump(.activities)
                toasts.error("Audiência cancelada, mas a sugestão continua na notificação.")
                await onDone()
                dismiss()
            } else {
                toasts.error(error)
            }
        }
    }
}
