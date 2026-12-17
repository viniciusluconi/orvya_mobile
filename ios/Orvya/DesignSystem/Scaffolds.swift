import OrvyaKit
import SwiftUI

// MARK: - Conteúdo carregado

/// Mostra o estado de um `Loader`: carregando, erro com "Tentar novamente" ou o conteúdo. Carrega ao aparecer e
/// atualiza ao puxar.
struct OAsyncContent<Value, Content: View>: View {
    let loader: Loader<Value>
    var loadingMessage: String?
    @ViewBuilder var content: (Value) -> Content

    init(_ loader: Loader<Value>, loadingMessage: String? = nil, @ViewBuilder content: @escaping (Value) -> Content) {
        self.loader = loader
        self.loadingMessage = loadingMessage
        self.content = content
    }

    var body: some View {
        Group {
            switch loader.state {
            case .idle, .loading:
                OLoadingView(message: loadingMessage)
            case let .failed(error):
                OErrorState(error: error) { await loader.load() }
            case let .loaded(value):
                content(value)
            }
        }
        .task {
            if case .idle = loader.state { await loader.load() }
        }
    }
}

// MARK: - Lista paginada

/// Lista paginada (cursor) no desenho do web: linhas sobre o fundo branco com separadores finos, vazio e erro,
/// rolagem infinita e puxar para atualizar. Cada linha recebe o item; o toque fica por conta da linha
/// (`NavigationLink(value:)` ou `Button`).
struct OPagedList<Item: Decodable & Sendable & Identifiable, Row: View, Header: View>: View {
    let loader: PagedLoader<Item>
    var emptyIcon: OIcon = .inbox
    var emptyTitle = "Nada por aqui"
    var emptyMessage: String?
    @ViewBuilder var header: () -> Header
    @ViewBuilder var row: (Item) -> Row

    init(_ loader: PagedLoader<Item>, emptyIcon: OIcon = .inbox, emptyTitle: String = "Nada por aqui", emptyMessage: String? = nil,
         @ViewBuilder header: @escaping () -> Header, @ViewBuilder row: @escaping (Item) -> Row) {
        self.loader = loader
        self.emptyIcon = emptyIcon
        self.emptyTitle = emptyTitle
        self.emptyMessage = emptyMessage
        self.header = header
        self.row = row
    }

    var body: some View {
        List {
            Section {
                // O cabeçalho (busca, filtros) ocupa a largura toda, sem a margem dos cartões.
                header()
                    .padding(.horizontal, -OSpace.page)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if !loader.loadedOnce && loader.isLoading {
                Section {
                    OSkeletonList()
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.oSurface)
                }
            } else if let error = loader.error, loader.items.isEmpty {
                OErrorState(error: error) { await loader.reload() }
                    .frame(minHeight: 360)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else if loader.items.isEmpty && loader.loadedOnce {
                OEmptyState(icon: emptyIcon, title: emptyTitle, message: emptyMessage)
                    .frame(minHeight: 360)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                // Linhas num cartão branco arredondado sobre o fundo cinza, com divisórias finas.
                Section {
                    ForEach(loader.items) { item in
                        row(item)
                            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                            .listRowSeparatorTint(Color.oBorderSubtle)
                            .listRowBackground(Color.oSurface)
                            .task { await loader.loadMoreIfNeeded(current: item) }
                    }
                } header: {
                    if let total = loader.total {
                        Text(total == 1 ? "1 resultado" : "\(BR.integer(total)) resultados")
                            .font(.oFootnote)
                            .foregroundStyle(Color.oTextMuted)
                            .textCase(nil)
                    }
                }
                if loader.isLoadingMore {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                } else if loader.hasMore, loader.loadMoreError != nil {
                    VStack(spacing: 6) {
                        Text("Não foi possível carregar mais itens.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                        OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loader.loadMore() } }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable { await loader.reload() }
        .task { if !loader.loadedOnce, !loader.isLoading { await loader.reload() } }
    }
}

extension OPagedList where Header == EmptyView {
    init(_ loader: PagedLoader<Item>, emptyIcon: OIcon = .inbox, emptyTitle: String = "Nada por aqui", emptyMessage: String? = nil,
         @ViewBuilder row: @escaping (Item) -> Row) {
        self.init(loader, emptyIcon: emptyIcon, emptyTitle: emptyTitle, emptyMessage: emptyMessage, header: { EmptyView() }, row: row)
    }
}

// MARK: - Formulários

/// Folha de formulário do app: título no topo, "Cancelar" à esquerda e a ação principal à direita (azul, com
/// indicador enquanto salva), campos empilhados no desenho do web e o erro geral em faixa vermelha.
struct OFormSheet<Content: View>: View {
    let title: String
    var confirmTitle = "Salvar"
    var isSaving = false
    var canConfirm = true
    var error: String?
    let onConfirm: () -> Void
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, confirmTitle: String = "Salvar", isSaving: Bool = false, canConfirm: Bool = true, error: String? = nil,
         onConfirm: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.confirmTitle = confirmTitle
        self.isSaving = isSaving
        self.canConfirm = canConfirm
        self.error = error
        self.onConfirm = onConfirm
        self.content = content
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    if let error { OBanner(error, tone: .danger).accessibilityIdentifier("form.error") }
                    content()
                }
                .padding(OSpace.page)
                .oReadableWidth(640)
            }
            .scrollDismissesKeyboard(.interactively)
            .oScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton(label: "Cancelar") { dismiss() }
                        .accessibilityIdentifier("form.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(confirmTitle, action: onConfirm)
                            .font(.inter(16, .semibold))
                            .disabled(!canConfirm)
                            .accessibilityIdentifier("form.save")
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
    }
}

/// Grupo de campos com título (divisões dos formulários longos).
struct OFormSection<Content: View>: View {
    let title: String?
    @ViewBuilder var content: () -> Content

    init(_ title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if let title { Text(title).oOverlineText().padding(.top, OSpace.sm) }
            content()
        }
    }
}

// MARK: - Grupo de linhas

/// Linhas dentro de um cartão (listas curtas nos detalhes e nas configurações). Separe as linhas com `ODivider()`.
struct ORowGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, OSpace.lg)
            .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorder, lineWidth: 1))
    }
}

/// Linha tocável de navegação/configuração com ícone, título, valor e seta.
struct ONavRow: View {
    let title: String
    var icon: OIcon?
    var value: String?
    var tint: Color = .oText
    var showsChevron = true
    let action: () -> Void

    init(_ title: String, icon: OIcon? = nil, value: String? = nil, tint: Color = .oText, showsChevron: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.value = value
        self.tint = tint
        self.showsChevron = showsChevron
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: OSpace.md) {
                if let icon { IconView(icon, size: 16).foregroundStyle(tint == .oText ? Color.oTextMuted : tint) }
                Text(title).font(.oCallout).foregroundStyle(tint)
                Spacer(minLength: 0)
                if let value { Text(value).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1) }
                if showsChevron { OChevron() }
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
