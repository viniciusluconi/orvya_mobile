import OrvyaKit
import SwiftUI

/// Painel de filtros da lista de processos (o "Filtrar" do web): tipo, importantes, grau, período, pessoas e vínculo
/// com o tribunal. Trabalha sobre uma cópia e aplica ao tocar em "Aplicar".
struct MatterListFiltersSheet: View {
    let onApply: (MatterFilters, [String: String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var f: MatterFilters
    @State private var labels: [String: String]
    @State private var preset: String
    @State private var responsible: String? = nil
    @State private var client: PickedEntity? = nil
    @State private var team: PickedEntity? = nil

    init(initial: MatterFilters, labels: [String: String], onApply: @escaping (MatterFilters, [String: String]) -> Void) {
        self.onApply = onApply
        _f = State(initialValue: initial)
        _labels = State(initialValue: labels)
        _preset = State(initialValue: initial.lastMovement?.from != nil || initial.lastMovement?.to != nil ? "custom" : "")
        _responsible = State(initialValue: initial.responsibleIds.first)
        _client = State(initialValue: initial.clientIds.first.map { PickedEntity(id: $0, label: labels["client:\($0)"] ?? "Cliente") })
        _team = State(initialValue: initial.teamId.map { PickedEntity(id: $0, label: labels["team:\($0)"] ?? "Equipe") })
    }

    private static let presets: [(key: String, label: String, days: Int)] = [
        ("today", "Hoje", 0), ("7", "7 dias", 7), ("30", "30 dias", 30), ("60", "60 dias", 60), ("90", "90 dias", 90),
    ]

    var body: some View {
        OFormSheet("Filtros", confirmTitle: "Aplicar") {
            apply()
        } content: {
            typeSection
            instanceSection
            periodSection
            peopleSection
            monitorSection
            OButton("Limpar filtros", icon: .funnelX, variant: .secondary, fullWidth: true) { clear() }
                .padding(.top, OSpace.sm)
                .accessibilityIdentifier("matters.filters.clear")
        }
    }

    // MARK: Seções

    private var typeSection: some View {
        OFormSection("Tipo") {
            OSelectField("Tipo de processo", selection: $f.type, options: [("ALL", "Todos")] + MatterLabels.types.map { ($0.value, $0.label) })
            OCheckbox(title: "Somente importantes", isOn: Binding(get: { f.important == true }, set: { f.important = $0 ? true : nil }))
        }
    }

    private var instanceSection: some View {
        OFormSection("Grau") {
            OSelectField("Grau do processo", selection: Binding(get: { f.instances.first ?? "ALL" }, set: { f.instances = $0 == "ALL" ? [] : [$0] }),
                         options: [("ALL", "Todos")] + MatterLabels.instances.map { ($0.value, $0.label) })
        }
    }

    private var periodKind: Binding<String> {
        Binding(get: { f.lastMovement?.kind ?? "" }, set: { kind in
            if kind.isEmpty {
                f.lastMovement = nil
                preset = ""
            } else {
                var lm = f.lastMovement ?? MatterPeriodFilter()
                lm.kind = kind
                f.lastMovement = lm
            }
        })
    }

    private var periodSection: some View {
        OFormSection("Período") {
            OSelectField("Tipo de data", selection: periodKind,
                         options: [("", "Qualquer data")] + MatterLabels.lastMovementKinds.map { ($0.value, $0.label) })
            if f.lastMovement != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: OSpace.sm) {
                        ForEach(Array(Self.presets.enumerated()), id: \.offset) { _, p in
                            OChip(title: p.label, isSelected: preset == p.key) {
                                preset = p.key
                                let today = LocalDate.today
                                f.lastMovement?.from = today.adding(days: -p.days)
                                f.lastMovement?.to = today
                            }
                        }
                        OChip(title: "Definir", isSelected: preset == "custom") { preset = "custom" }
                    }
                }
                if preset == "custom" {
                    OOptionalDateField("Do dia", date: localBinding(\.from))
                    OOptionalDateField("Até o dia", date: localBinding(\.to))
                }
            }
        }
    }

    private func localBinding(_ key: WritableKeyPath<MatterPeriodFilter, LocalDate?>) -> Binding<Date?> {
        Binding(get: { f.lastMovement?[keyPath: key]?.localDate }, set: { date in
            f.lastMovement?[keyPath: key] = date.map { LocalDate($0) }
        })
    }

    private var peopleSection: some View {
        OFormSection("Pessoas") {
            OMemberField("Responsável", selection: $responsible)
            OEntityField("Cliente", type: .client, selection: $client, placeholder: "Digite o nome do cliente")
            OEntityField("Equipe", type: .team, selection: $team, placeholder: "Selecione a equipe")
        }
    }

    private var monitorSection: some View {
        OFormSection("Vínculo com o tribunal") {
            ForEach(Array(MatterLabels.monitorStatuses.enumerated()), id: \.offset) { _, option in
                OCheckbox(title: option.label, isOn: Binding(get: { f.monitorStatus.contains(option.value) }, set: { on in
                    if on {
                        if !f.monitorStatus.contains(option.value) { f.monitorStatus.append(option.value) }
                    } else {
                        f.monitorStatus.removeAll { $0 == option.value }
                    }
                }))
            }
        }
    }

    // MARK: Ações

    private func clear() {
        let status = f.status
        f = MatterFilters.default
        f.status = status
        preset = ""
        responsible = nil
        client = nil
        team = nil
    }

    private func apply() {
        var out = f
        out.responsibleIds = responsible.map { [$0] } ?? []
        out.clientIds = client.map { [$0.id] } ?? []
        out.teamId = team?.id
        if let r = responsible, let name = MembersCache.shared.name(for: r) { labels["user:\(r)"] = name }
        if let client { labels["client:\(client.id)"] = client.label }
        if let team { labels["team:\(team.id)"] = team.label }
        // Período sem datas só vale para "Sem movimento" (como o web).
        if let lm = out.lastMovement, lm.from == nil, lm.to == nil, lm.kind != "NO_MOVEMENT" {
            out.lastMovement = nil
        }
        onApply(out, labels)
        dismiss()
    }
}
