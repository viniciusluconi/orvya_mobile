import OrvyaKit
import SwiftUI

/// Lixeira: atividades excluídas nos últimos 30 dias, com Restaurar (uma ou várias).
struct ActivityTrashView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var items: [Activity] = []
    @State private var error: Error?
    @State private var loaded = false
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<String> = []
    @State private var busy = false

    var body: some View {
        let tz = session.activityTimeZone
        let readOnly = session.activityReadOnly
        List(selection: $selection) {
            Group {
                Section {
                    ForEach(items) { a in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title).lineLimit(2)
                            Text("\(a.type.label) · Exclusão definitiva em \(BR.date(a.purgeAt, timeZone: tz))")
                                .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                        }
                        .swipeActions {
                            if !readOnly {
                                Button { Task { await restore([a]) } } label: { Label("Restaurar", systemImage: "arrow.uturn.backward") }
                                    .tint(Color.brandPrimary)
                            }
                        }
                        .contextMenu {
                            if !readOnly {
                                Button { Task { await restore([a]) } } label: { Label("Restaurar", systemImage: "arrow.uturn.backward") }
                            }
                        }
                    }
                } footer: {
                    if !items.isEmpty {
                        Text("As atividades ficam aqui por 30 dias e depois são removidas definitivamente.")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .overlay {
            if let error, items.isEmpty {
                ErrorStateView(error: error) { await load() }
            } else if !loaded {
                LoadingStateView()
            } else if items.isEmpty {
                EmptyStateView(title: "Lixeira vazia", message: "As atividades excluídas ficam aqui por 30 dias.", systemImage: "trash")
            }
        }
        .environment(\.editMode, $editMode)
        .disabled(busy)
        .navigationTitle("Lixeira")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(editMode.isEditing)
        .hidesTabBar(editMode.isEditing)
        .toolbar {
            if !readOnly && !items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button(editMode.isEditing ? "OK" : "Selecionar") {
                        editMode = editMode.isEditing ? .inactive : .active
                        selection = []
                    }
                    .disabled(busy)
                }.orvyaHeaderTint() }
            }
            if editMode.isEditing {
                // A barra fica fora do `.disabled(busy)` da lista: enquanto restaura, os botões travam e o indicador aparece
                // (um segundo toque restaurava as mesmas atividades de novo).
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(selection.count == items.count ? "Limpar seleção" : "Selecionar todas") {
                        selection = selection.count == items.count ? [] : Set(items.map(\.id))
                    }
                    .disabled(busy)
                    Spacer()
                    if busy {
                        ProgressView()
                    } else {
                        Button(selection.isEmpty ? "Restaurar" : "Restaurar (\(selection.count))") { Task { await restore(items.filter { selection.contains($0.id) }) } }
                            .disabled(selection.isEmpty)
                            .accessibilityIdentifier("activities.lixeira.restaurar")
                    }
                }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .accessibilityIdentifier("activities.lixeira")
    }

    private func load() async {
        do {
            items = try await ActivitiesService(client: session.client).trash().items
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
        loaded = true
    }

    private func restore(_ rows: [Activity]) async {
        busy = true
        defer { busy = false }
        var ok = 0
        var firstError: Error?
        for a in rows {
            do {
                _ = try await ActivitiesService(client: session.client).restore(id: a.id)
                ok += 1
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError, ok == 0 { toasts.error(firstError) }
        else if firstError != nil { toasts.error("\(ok) de \(rows.count) atividades restauradas.") }
        else { toasts.success(ok == 1 ? "A atividade foi restaurada." : "\(ok) atividades restauradas.") }
        selection = []
        editMode = .inactive
        ActivityEvents.shared.changed()
        await load()
    }
}
