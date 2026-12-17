import OrvyaKit
import SwiftUI

/// Configurações › Equipe: equipes do escritório (`/office/teams`), usadas para restringir o acesso aos processos.
struct CfgTeamsScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var teams: LoadState<[OfficeTeam]> = .idle
    @State private var form: CfgTeamTarget?
    @State private var confirmDelete: OfficeTeam?
    @State private var runner = ActionRunner()

    enum CfgTeamTarget: Identifiable {
        case new
        case edit(OfficeTeam)
        var id: String {
            switch self {
            case .new: "new"
            case let .edit(t): t.id
            }
        }
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        List {
            AcctFootnote("Use equipes para restringir o acesso aos processos: um processo com acesso \"Equipe\" só aparece para os membros dela.")
                .padding(.horizontal, OSpace.page)
                .padding(.vertical, OSpace.md)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
            rows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.oBackground)
        .refreshable { await load() }
        .navigationTitle("Equipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { form = .new } label: { IconView(.plus, size: 20) }
                    .disabled(readOnly)
                    .accessibilityLabel("Adicionar equipe")
                    .accessibilityIdentifier("settings.teams.add")
            }
        }
        .task { if case .idle = teams { await load() } }
        .sheet(item: $form) { target in
            switch target {
            case .new: CfgTeamFormSheet(team: nil) { Task { await load() } }
            case let .edit(t): CfgTeamFormSheet(team: t) { Task { await load() } }
            }
        }
        .confirmationDialog("Excluir equipe", isPresented: isPresent($confirmDelete), titleVisibility: .visible, presenting: confirmDelete) { t in
            Button("Excluir", role: .destructive) { Task { await remove(t) } }
            Button("Cancelar", role: .cancel) {}
        } message: { t in
            Text("Os processos com acesso \"Equipe\" deixarão de estar vinculados a \(t.name).")
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch teams {
        case .idle, .loading:
            OSkeletonList(rows: 4).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .failed(error):
            OErrorState(error: error) { await load() }.frame(minHeight: 320).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
        case let .loaded(list):
            if list.isEmpty {
                OEmptyState(icon: .users, title: "Nenhuma equipe cadastrada", message: "Crie equipes para organizar quem vê cada processo.",
                            actionTitle: readOnly ? nil : "Adicionar equipe") { form = .new }
                    .frame(minHeight: 320).listRowSeparator(.hidden).listRowBackground(Color.oBackground)
            }
            ForEach(list) { t in
                Button { if !readOnly { form = .edit(t) } } label: {
                    OListRow(t.name, subtitle: t.members.isEmpty ? "Sem membros" : t.members.map(\.name).joined(separator: ", "),
                             leading: { IconTile(icon: .users, tone: .primary, size: 36) },
                             trailing: { OCounter(value: t.members.count, tone: .neutral) })
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                .listRowBackground(Color.oBackground)
                .listRowSeparatorTint(Color.oBorderSubtle)
                .swipeActions(edge: .trailing) {
                    if !readOnly {
                        Button(role: .destructive) { confirmDelete = t } label: { Label("Excluir", icon: .trashAlt) }
                    }
                }
                .contextMenu {
                    if !readOnly {
                        Button { form = .edit(t) } label: { Label("Editar", icon: .edit) }
                        Button(role: .destructive) { confirmDelete = t } label: { Label("Excluir", icon: .trashAlt) }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            teams = .loaded(try await OfficeAdminService(client: session.client).teams())
        } catch APIError.cancelled {
        } catch {
            if case .loaded = teams, (error as? APIError)?.isNetwork == true { return }
            teams = .failed(error)
        }
    }

    private func remove(_ t: OfficeTeam) async {
        let svc = OfficeAdminService(client: session.client)
        let ok = await runner.acctPerform(toasts, success: "A equipe foi excluída.") { _ in try await svc.deleteTeam(id: t.id) }
        if ok { await load() }
    }
}

/// Criar ou editar uma equipe: nome e membros.
private struct CfgTeamFormSheet: View {
    let team: OfficeTeam?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var memberIds: [String] = []
    @State private var runner = ActionRunner()
    @State private var filled = false

    var body: some View {
        OFormSheet(team == nil ? "Adicionar equipe" : "Editar equipe", isSaving: runner.isRunning,
                   canConfirm: !name.trimmingCharacters(in: .whitespaces).isEmpty, error: generalError, onConfirm: { Task { await save() } }) {
            OTextField("Nome", text: $name, placeholder: "Ex.: Trabalhista", required: true, error: runner.message(for: "name"),
                       identifier: "settings.team.name")
            OMembersMultiField("Membros", selection: $memberIds)
            if let e = runner.message(for: "memberIds") { Text(e).font(.oFootnote).foregroundStyle(Color.oDanger) }
        }
        .onAppear {
            guard !filled else { return }
            filled = true
            name = team?.name ?? ""
            memberIds = team?.members.map(\.userId) ?? []
        }
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func save() async {
        let svc = OfficeAdminService(client: session.client)
        let n = name
        let ids = memberIds
        let id = team?.id
        let ok = await runner.run { _ in
            if let id {
                _ = try await svc.updateTeam(id: id, name: n, memberIds: ids)
            } else {
                _ = try await svc.createTeam(name: n, memberIds: ids)
            }
        }
        if ok {
            toasts.success(id == nil ? "Equipe criada." : "Equipe atualizada.")
            onSaved()
            dismiss()
        }
    }
}
