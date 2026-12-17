import OrvyaKit
import SwiftUI

/// Início: a saudação e os três cards do resumo do web (`WorkspaceOverview`): Compromissos, Processos e Assinatura
/// digital (este só com o ODSign ligado). Cada linha tem o rótulo à esquerda e o número à direita (em vermelho quando
/// há atrasados) e abre a seção correspondente.
struct WorkspaceScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: WorkspaceHomeModel?

    var body: some View {
        Group {
            if let model {
                WorkspaceHomeContent(model: model)
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .task {
            if model == nil {
                let m = WorkspaceHomeModel(client: session.client, timeZone: session.me?.timeZone ?? .current,
                                           odsign: session.me?.flag("odsign") == true)
                model = m
                await m.load()
            }
        }
    }
}

@MainActor
@Observable
final class WorkspaceHomeModel {
    private let service: WorkspaceService
    private let timeZone: TimeZone
    let odsign: Bool
    private(set) var summary: WorkspaceSummary?
    private(set) var summaryError: Error?
    private(set) var envelopesInProgress: Int?
    private(set) var envelopeTotals: WorkspaceEnvelopeTotals?
    private(set) var loading = false

    init(client: APIClient, timeZone: TimeZone, odsign: Bool) {
        service = WorkspaceService(client: client)
        self.timeZone = timeZone
        self.odsign = odsign
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            summary = try await service.summary()
            summaryError = nil
        } catch is CancellationError {
        } catch APIError.cancelled {
        } catch {
            if summary == nil { summaryError = error }
        }
        guard odsign else { return }
        if let counts = try? await service.envelopeCounts() { envelopesInProgress = counts.progress ?? 0 }
        let today = LocalDate(Date(), timeZone: timeZone)
        if let totals = try? await service.completedEnvelopes(today: today, timeZone: timeZone) { envelopeTotals = totals }
    }
}

private struct WorkspaceHomeContent: View {
    let model: WorkspaceHomeModel
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                Text(greeting)
                    .font(.oLargeTitle)
                    .foregroundStyle(Color.oText)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, OSpace.sm)
                if let error = model.summaryError, model.summary == nil {
                    OErrorState(error: error) { await model.load() }
                        .frame(minHeight: 280)
                } else {
                    commitments
                    matters
                    if model.odsign { signatures }
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await model.load() }
        .onChange(of: ChangeFeed.shared.version(for: .activities)) { _, _ in Task { await model.load() } }
        .onChange(of: ChangeFeed.shared.version(for: .matters)) { _, _ in Task { await model.load() } }
    }

    private var greeting: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = session.me?.timeZone ?? .current
        let hour = calendar.component(.hour, from: Date())
        let salutation = hour >= 5 && hour < 12 ? "Bom dia" : (hour >= 12 && hour < 18 ? "Boa tarde" : "Boa noite")
        let name = session.me?.user.displayName ?? ""
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return first.isEmpty ? salutation : "\(salutation), \(first)"
    }

    private var commitments: some View {
        let c = model.summary?.commitments
        return WorkspaceSummaryCard(title: "Compromissos", icon: .calendarAlt, rows: [
            WorkspaceMetric(label: "Hoje", value: c?.today, identifier: "workspace.today") { router.select(.agenda) },
            WorkspaceMetric(label: "Atrasados", value: c?.overdue, alert: true, identifier: "workspace.overdue") { router.select(.activities) },
            WorkspaceMetric(label: "Próximos 7 dias", value: c?.next7Days, identifier: "workspace.next7") { router.select(.agenda) },
        ])
    }

    private var matters: some View {
        let m = model.summary?.matters
        return WorkspaceSummaryCard(title: "Processos", icon: .folder, rows: [
            WorkspaceMetric(label: "Andamentos hoje", value: m?.newMovementsToday, identifier: "workspace.movements") { router.select(.matters) },
            WorkspaceMetric(label: "Parados há 30 dias", value: m?.withoutMovements30dActive, identifier: "workspace.idle30") { router.select(.matters) },
            WorkspaceMetric(label: "Parados há 60 dias", value: m?.withoutMovements60dActive, identifier: "workspace.idle60") { router.select(.matters) },
        ])
    }

    private var signatures: some View {
        WorkspaceSummaryCard(title: "Assinatura digital", icon: .odsign, rows: [
            WorkspaceMetric(label: "Em curso", value: model.envelopesInProgress, identifier: "workspace.envelopesProgress") { router.select(.signatures) },
            WorkspaceMetric(label: "Concluídos hoje", value: model.envelopeTotals?.today, identifier: "workspace.envelopesToday") { router.select(.signatures) },
            WorkspaceMetric(label: "Concluídos na semana", value: model.envelopeTotals?.week, identifier: "workspace.envelopesWeek") { router.select(.signatures) },
        ])
    }
}

/// Uma linha de métrica dos cards do Início.
struct WorkspaceMetric: Identifiable {
    let id = UUID()
    let label: String
    let value: Int?
    var alert = false
    var identifier: String
    let action: () -> Void

    init(label: String, value: Int?, alert: Bool = false, identifier: String, action: @escaping () -> Void) {
        self.label = label
        self.value = value
        self.alert = alert
        self.identifier = identifier
        self.action = action
    }
}

/// Card do resumo do web (`SummaryBlock`): ícone pequeno e título no cinza; as métricas em linhas de rótulo e número.
private struct WorkspaceSummaryCard: View {
    let title: String
    let icon: OIcon
    let rows: [WorkspaceMetric]

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: 6) {
                IconView(icon, size: 12).foregroundStyle(Color.oTextMuted)
                Text(title).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    Button(action: row.action) {
                        HStack(spacing: OSpace.md) {
                            Text(row.label).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1)
                            Spacer(minLength: 0)
                            if let value = row.value {
                                Text(BR.integer(value))
                                    .font(.oCallout)
                                    .monospacedDigit()
                                    .foregroundStyle(row.alert && value > 0 ? Color.oDanger : Color.oText)
                            } else {
                                RoundedRectangle(cornerRadius: 3).fill(Color.oSubtle).frame(width: 24, height: 14)
                            }
                            OChevron()
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(row.identifier)
                    .accessibilityLabel("\(row.label): \(row.value.map(String.init) ?? "carregando")")
                }
            }
        }
        .oCard()
    }
}
