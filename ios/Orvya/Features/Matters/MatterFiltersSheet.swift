import OrvyaKit
import SwiftUI

/// Filtros da lista de processos (situação, tipo, período, pessoas, vínculo com o tribunal e grau), aplicados ao tocar em
/// Aplicar filtros.
struct MatterFiltersSheet: View {
    let onApply: (MatterFilters, [String: String]) -> Void

    @Environment(\.dismiss) var dismiss
    @Environment(SessionStore.self) var session

    @State var f: MatterFilters
    @State var labels: [String: String]
    @State var personKind: String
    @State var periodKind: String
    @State var preset: String
    @State var from: Date
    @State var to: Date
    @State var responsible: String? = nil
    @State var client: SuggestOption? = nil
    @State var team: SuggestOption? = nil
    @State var members: [MemberLookup] = []

    private static let presets: [(key: String, label: String, days: Int)] = [
        ("today", "Hoje", 0), ("7", "Últimos 7 dias", 7), ("30", "Últimos 30 dias", 30), ("60", "Últimos 60 dias", 60), ("90", "Últimos 90 dias", 90),
    ]

    init(initial: MatterFilters, labels: [String: String], onApply: @escaping (MatterFilters, [String: String]) -> Void) {
        self.onApply = onApply
        _f = State(initialValue: initial)
        _labels = State(initialValue: labels)
        _personKind = State(initialValue: !initial.clientIds.isEmpty ? "CLIENT" : initial.teamId != nil ? "TEAM" : "RESPONSIBLE")
        _periodKind = State(initialValue: initial.lastMovement?.kind ?? "LAST_MOVEMENT")
        let hasRange = initial.lastMovement?.from != nil || initial.lastMovement?.to != nil
        _preset = State(initialValue: hasRange ? "custom" : "")
        _from = State(initialValue: initial.lastMovement?.from?.localDate ?? Date())
        _to = State(initialValue: initial.lastMovement?.to?.localDate ?? Date())
        _responsible = State(initialValue: initial.responsibleIds.first)
        _client = State(initialValue: initial.clientIds.first.map { SuggestOption(id: $0, label: labels["client:\($0)"] ?? "Cliente") })
        _team = State(initialValue: initial.teamId.map { SuggestOption(id: $0, label: labels["team:\($0)"] ?? "Equipe") })
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Situação") {
                        Picker("Situação", selection: $f.status) {
                            ForEach(MatterLabels.statuses, id: \.value) { Text($0.label).tag($0.value) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("matters.filtro.situacao")
                    }
                    Section("Tipo") {
                        Toggle("Judicial", isOn: typeBinding("LAWSUIT"))
                        Toggle("Extrajudicial", isOn: typeBinding("CASE"))
                        Toggle("Processos importantes", isOn: Binding(get: { f.important == true }, set: { f.important = $0 ? true : nil }))
                    }
                    Section("Período") {
                        Picker("Tipo de data", selection: $periodKind) {
                            ForEach(MatterLabels.lastMovementKinds, id: \.value) { Text($0.label).tag($0.value) }
                        }
                        Picker("Período", selection: $preset) {
                            Text("Qualquer data").tag("")
                            ForEach(Self.presets, id: \.key) { Text($0.label).tag($0.key) }
                            Text("Definir").tag("custom")
                        }
                        if preset == "custom" {
                            DatePicker("Do dia", selection: $from, displayedComponents: .date)
                            DatePicker("Até o dia", selection: $to, in: from..., displayedComponents: .date)
                        }
                    }
                    Section("Pessoas") {
                        Picker("Filtrar por", selection: $personKind) {
                            Text("Responsável").tag("RESPONSIBLE")
                            Text("Cliente").tag("CLIENT")
                            Text("Equipe").tag("TEAM")
                        }
                        switch personKind {
                        case "CLIENT":
                            MatterSuggestField(title: "Cliente", type: .contact, selection: $client, placeholder: "Todos")
                        case "TEAM":
                            MatterSuggestField(title: "Equipe", type: .team, selection: $team, placeholder: "Todas")
                        default:
                            MatterMemberField(title: "Responsável", userId: $responsible)
                            if responsible != nil {
                                Button("Todos os responsáveis") { responsible = nil }
                            }
                        }
                    }
                    Section("Vínculo com o tribunal") {
                        ForEach(MatterLabels.monitorStatuses, id: \.value) { status in
                            Toggle(status.label, isOn: Binding(
                                get: { f.monitorStatus.contains(status.value) },
                                set: { on in
                                    f.monitorStatus.removeAll { $0 == status.value }
                                    if on { f.monitorStatus.append(status.value) }
                                }))
                        }
                    }
                    Section("Grau do processo") {
                        Picker("Grau", selection: Binding(get: { f.instances.first ?? "ALL" }, set: { f.instances = $0 == "ALL" ? [] : [$0] })) {
                            ForEach(MatterLabels.instances.filter { $0.value != "OTHER" }, id: \.value) { Text($0.label).tag($0.value) }
                            Text("Todos").tag("ALL")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Filtros")
            .navigationBarTitleDisplayMode(.inline)
            .environment(\.locale, BR.locale)
            .task { members = (try? await LookupService(client: session.client).members()) ?? [] }
            .toolbar {
                // Como os formulários do Astrea: voltar em círculo no topo e as ações em largura total embaixo.
                ToolbarItem(placement: .topBarLeading) { Group {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Voltar")
                    .accessibilityIdentifier("matters.filtro.voltar")
                }.orvyaHeaderTint() }
            }
            // "Limpar" e "Aplicar filtros" fixos embaixo, lado a lado, sem rolar até o fim da folha. Limpar não apaga
            // dados: botão cinza, sem o vermelho das ações destrutivas.
            .orvyaBottomBar {
                Button("Limpar") { reset() }
                    .buttonStyle(.orvyaSecondary)
                    .accessibilityIdentifier("matters.filtro.limpar")
                Button("Aplicar filtros") { apply() }
                    .buttonStyle(.orvyaPrimary)
                    .accessibilityIdentifier("matters.filtro.aplicar")
            }
        }
    }

    /// Tipos marcados: um só filtra; nenhum ou os dois mostram todos.
    private func typeBinding(_ type: String) -> Binding<Bool> {
        Binding(get: { f.type == type }, set: { on in
            if on { f.type = type } else if f.type == type { f.type = "ALL" }
        })
    }

    private func reset() {
        f = .default
        personKind = "RESPONSIBLE"
        periodKind = "LAST_MOVEMENT"
        preset = ""
        responsible = nil
        client = nil
        team = nil
    }

    private func apply() {
        var out = f
        let today = LocalDate.today
        switch preset {
        case "":
            out.lastMovement = periodKind == "NO_MOVEMENT" ? MatterPeriodFilter(kind: periodKind) : nil
        case "custom":
            // "Até o dia" antes de "Do dia" (o seletor só limita o que mostra): vale o próprio dia inicial.
            out.lastMovement = MatterPeriodFilter(kind: periodKind, from: matterLocalDate(from), to: matterLocalDate(max(from, to)))
        default:
            let days = Self.presets.first { $0.key == preset }?.days ?? 0
            out.lastMovement = MatterPeriodFilter(kind: periodKind, from: today.adding(days: -days), to: today)
        }
        out.responsibleIds = []
        out.clientIds = []
        out.teamId = nil
        var newLabels = labels
        switch personKind {
        case "CLIENT":
            if let client {
                out.clientIds = [client.id]
                newLabels["client:\(client.id)"] = client.label
            }
        case "TEAM":
            if let team {
                out.teamId = team.id
                newLabels["team:\(team.id)"] = team.label
            }
        default:
            if let responsible {
                out.responsibleIds = [responsible]
                newLabels["user:\(responsible)"] = memberName(responsible)
            }
        }
        onApply(out, newLabels)
        dismiss()
    }

    private func memberName(_ id: String) -> String {
        if id == session.me?.user.id { return session.me?.user.name ?? "" }
        return members.first { $0.userId == id }?.name ?? labels["user:\(id)"] ?? ""
    }
}
