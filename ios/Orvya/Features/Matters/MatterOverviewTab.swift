import OrvyaKit
import SwiftUI

/// Visão geral do processo no iPhone: dados processuais e partes e envolvidos (o título fica na barra de navegação;
/// andamentos, documentos e financeiro estão nas próprias abas). O bloco "Próximas atividades" saiu a pedido do dono
/// do produto (30/11/2026); as atividades seguem na aba Atividades.
struct MatterOverviewTab: View {
    let overview: MatterOverview
    let refreshToken: Int
    let open: (MatterSheet) -> Void
    let select: (MatterTab, String?) -> Void
    let refresh: () async -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @State var documents: [String: String] = [:]
    @State var showAllParties = false

    private var m: MatterDetail { overview.matter }
    private var readOnly: Bool { session.matterReadOnly }
    private var canChange: Bool { m.permissions.canEdit && !readOnly }
    private var tz: TimeZone { session.matterTimeZone }

    var body: some View {
        List {
            Group {
                dataSection
                partiesSection
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .refreshable { await refresh() }
        .task(id: "\(m.id)-\(refreshToken)") { await loadExtras() }
        .accessibilityIdentifier("matters.visaoGeral")
    }

    private func loadExtras() async {
        let linked = MattersLinkedService(client: session.client)
        let ids = Array(Set(m.parties.map(\.contactId)))
        if let docs = try? await linked.contactDocuments(ids: ids) {
            documents = Dictionary(docs.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
        }
    }

    // MARK: - Dados processuais

    private var dataSection: some View {
        Section {
            if m.isLawsuit {
                InfoRow(label: "Número CNJ", value: m.cnjFormatted ?? "Não informado")
                InfoRow(label: "Classe", value: m.actionType)
                InfoRow(label: "Tribunal", value: m.court?.code)
                InfoRow(label: "Juízo", value: m.courtText.nilIfBlank)
                InfoRow(label: "Instância", value: m.instance.map { MatterLabels.instance($0) })
                InfoRow(label: "Segredo de justiça", value: m.judicialSecrecy == true ? "Sim" : nil)
                if let d = m.distributedAt {
                    let elapsed = m.isActive ? MatterElapsed.since(d, today: LocalDate(Date(), timeZone: tz)) : nil
                    InfoRow(label: "Distribuição", value: BR.date(d) + (elapsed.map { " (\($0))" } ?? ""))
                }
                InfoRow(label: "Tipo", value: MatterLabels.type(m.type))
                InfoRow(label: "Ficha", value: m.recordNumber)
                InfoRow(label: "Valor da causa", value: m.claimValue.map { BR.money($0) })
                if let url = m.tribunalUrl.flatMap({ URL(string: $0) }) {
                    Link(destination: url) { Label("Abrir no tribunal", systemImage: "arrow.up.right.square") }
                }
            } else {
                InfoRow(label: "Tipo", value: MatterLabels.type(m.type))
                InfoRow(label: "Ficha", value: m.recordNumber)
            }
            InfoRow(label: "Criado em", value: m.createdAt.map { BR.date($0, timeZone: tz) })
            InfoRow(label: "Criado por", value: m.createdByName)
            if let origin = m.fromConsultation {
                RouteLink(AppRoute.consultation(id: origin.id)) {
                    LabeledContent("Atendimento de origem", value: origin.subject)
                }
            }
        } header: {
            MatterSectionHeader(title: "Dados processuais") {
                if canChange { MatterEditButton(label: "Editar dados processuais") { open(.edit(.process)) } }
            }
        }
    }

    // MARK: - Partes

    private func partyRow(_ p: MatterParty, role: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(p.contactName).lineLimit(2)
                if p.isMainClient {
                    StatusBadge(text: "Cliente principal", tone: .info)
                } else if p.isClient {
                    StatusBadge(text: "Cliente")
                }
            }
            Text([role, documents[p.contactId]?.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
                .monospacedDigit()
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private struct RoleGroup: Identifiable {
        let id: String
        let role: String
        let parties: [MatterParty]
    }

    private func groups(pole: String?) -> [RoleGroup] {
        let rows = m.parties.filter { p in
            let effective = p.pole == "THIRD" ? nil : p.effectivePole
            return effective == pole
        }
        var order: [String] = []
        var byRole: [String: [MatterParty]] = [:]
        for p in rows {
            let role = p.roleName?.nilIfBlank ?? "Sem qualificação"
            if byRole[role] == nil { order.append(role) }
            byRole[role, default: []].append(p)
        }
        return order.map { RoleGroup(id: "\(pole ?? "other")-\($0)", role: $0, parties: byRole[$0] ?? []) }
    }

    private var partiesSection: some View {
        Section {
            if m.parties.isEmpty {
                Text("Nenhuma parte cadastrada").foregroundStyle(Color.graphite)
            }
            // Uma linha por parte, com a qualificação na segunda linha: várias NavigationLinks dentro de uma só linha da
            // lista disputam o toque (a linha inteira vira um botão).
            ForEach(["ACTIVE", "PASSIVE", "OTHER"], id: \.self) { key in
                ForEach(groups(pole: key == "OTHER" ? nil : key)) { group in
                    ForEach(showAllParties ? group.parties : Array(group.parties.prefix(4))) { p in
                        RouteLink(AppRoute.contact(id: p.contactId)) {
                            partyRow(p, role: group.role)
                        }
                    }
                }
            }
            if groups(pole: "ACTIVE").contains(where: { $0.parties.count > 4 }) || groups(pole: "PASSIVE").contains(where: { $0.parties.count > 4 })
                || groups(pole: nil).contains(where: { $0.parties.count > 4 }) {
                Button(showAllParties ? "Mostrar menos partes" : "Ver todas as partes (\(m.parties.count))") { showAllParties.toggle() }
            }
        } header: {
            MatterSectionHeader(title: "Partes e envolvidos") {
                if canChange { MatterEditButton(label: "Editar partes e envolvidos") { open(.edit(.parties)) } }
            }
        }
    }
}
