import Observation
import OrvyaKit
import SwiftUI

// Componentes e utilidades do módulo de Processos (prefixo `Matter` para não colidir com os outros grupos).

/// Fuso das datas exibidas (preferência da pessoa; padrão America/Sao_Paulo).
extension SessionStore {
    var matterTimeZone: TimeZone { me?.timeZone ?? .saoPaulo }
    var matterReadOnly: Bool { me?.isReadOnly ?? true }
}

/// Data civil a partir do seletor (dia do aparelho).
func matterLocalDate(_ date: Date) -> LocalDate { LocalDate(date, timeZone: .current) }

/// Instante de um dia e hora civis no fuso informado (sugestões de audiência, datas sem hora).
func matterInstant(_ day: LocalDate, hour: Int = 12, minute: Int = 0, timeZone: TimeZone = .current) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    return cal.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute)) ?? Date()
}

/// "HH:MM" de um instante no fuso do aparelho.
func matterTimeString(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}

/// Executa uma ação rápida com retorno visual: sucesso só depois da confirmação do servidor.
@MainActor
@discardableResult
func matterPerform(_ toasts: ToastCenter, success: String? = nil, _ work: () async throws -> Void) async -> Bool {
    do {
        try await work()
        if let success { toasts.success(success) }
        return true
    } catch APIError.cancelled {
        return false
    } catch {
        toasts.error(error)
        return false
    }
}

/// Avisa a lista de processos que um processo mudou no detalhe (edição, importante, encerramento, vínculo com o
/// tribunal, apensos, andamentos, exclusão): a lista aberta por baixo da folha se atualiza, como a invalidação do web.
@MainActor
@Observable
final class MatterEvents {
    static let shared = MatterEvents()
    private(set) var revision = 0

    func changed() { revision += 1 }
}

/// Ícone do vínculo com o tribunal: ativo (verde), com problema (âmbar) ou desligado.
struct MatterMonitorIcon: View {
    let monitored: Bool
    let status: String?

    var body: some View {
        let state = MatterLabels.monitorState(monitored: monitored, status: status)
        Image(systemName: state == .active ? "wifi" : state == .problem ? "wifi.exclamationmark" : "wifi.slash")
            .font(.orvya(.subheadline, weight: .semibold))
            .foregroundStyle(state == .active ? Color.statusSuccess : state == .problem ? Color.statusWarning : Color.orvyaIcon)
            .accessibilityLabel(MatterLabels.monitorDescription(monitored: monitored, status: status))
    }
}

/// Copiar para a área de transferência (número do processo).
struct MatterCopyButton: View {
    let text: String
    var label = "Copiar número do processo"
    var message = "Número do processo copiado."

    @Environment(ToastCenter.self) var toasts

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            toasts.success(message)
        } label: {
            Image(systemName: OrvyaIcon.copy).orvyaActionIcon()
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }
}

/// Título de seção com ação à direita (lápis ou +), como os cards do web. A ação usa o tamanho do texto de seção
/// realçado (não o corpo), para o cabeçalho não ficar mais alto nem o ícone maior que o título.
struct MatterSectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 0)
            trailing()
                .font(.orvya(.subheadline, weight: .semibold))
                .textCase(nil)
        }
    }
}

/// Ícone de ação dos cabeçalhos de seção (+, lápis, …), no tamanho dos ícones das pílulas do cabeçalho, com 44 pt de toque.
struct MatterHeaderIcon: View {
    let systemImage: String

    init(_ systemImage: String) {
        self.systemImage = systemImage
    }

    var body: some View {
        Image(systemName: systemImage).orvyaActionIcon()
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// "Nenhum selecionado", "1 selecionado", "3 selecionados" (barras de seleção em lote).
func matterSelectionText(_ count: Int) -> String {
    switch count {
    case 0: "Nenhum selecionado"
    case 1: "1 selecionado"
    default: "\(BR.integer(count)) selecionados"
    }
}

extension MatterSectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        trailing = { EmptyView() }
    }
}

/// Botão de editar do cabeçalho das seções.
struct MatterEditButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MatterHeaderIcon(OrvyaIcon.edit)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }
}

/// Seleção com busca em `/suggest`, com a opção de criar um nome novo (partes, qualificações e classes).
struct MatterSuggestField: View {
    let title: String
    let type: SuggestType
    @Binding var selection: SuggestOption?
    var creatable = false
    var placeholder = "Selecionar"
    var exclude: Set<String> = []
    var identifier: String?
    /// Campo cinza de adicionar (o "+" e o título, sem o valor) para a escolha que se soma a uma lista ("Adicionar
    /// cliente"); sem ele, a linha com o título e o valor escolhido.
    var addField = false

    @State var presented = false

    var body: some View {
        trigger
            .accessibilityIdentifier(identifier ?? "matters.picker.\(type.rawValue)")
            .sheet(isPresented: $presented) {
                NavigationStack {
                    MatterSuggestList(type: type, title: title, creatable: creatable, exclude: exclude) { option in
                        selection = option
                        presented = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { presented = false } }.orvyaHeaderTint() }
                        if selection != nil {
                            ToolbarItem(placement: .destructiveAction) { Group {
                                Button("Limpar") {
                                    selection = nil
                                    presented = false
                                }
                            }.orvyaHeaderTint() }
                        }
                    }
                }
                .presentationDetents([.large])
            }
    }

    @ViewBuilder
    private var trigger: some View {
        if addField {
            Button {
                presented = true
            } label: {
                Label(title, systemImage: "plus")
            }
            .orvyaAddField()
        } else {
            Button {
                presented = true
            } label: {
                LabeledContent(title) {
                    Text(selection?.label ?? placeholder)
                        .foregroundStyle(selection == nil ? Color.graphite : Color.orvyaInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
                // A linha inteira responde ao toque mesmo com estilo .plain (vários campos na mesma linha do formulário).
                .contentShape(Rectangle())
            }
            .foregroundStyle(Color.orvyaInk)
        }
    }
}

/// Lista de busca do `MatterSuggestField`.
struct MatterSuggestList: View {
    let type: SuggestType
    let title: String
    var creatable = false
    var exclude: Set<String> = []
    let onSelect: (SuggestOption) -> Void

    @Environment(SessionStore.self) var session
    @State var query = ""
    @State var results: [SuggestOption] = []
    @State var error: Error? = nil
    @State var loading = false

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            Group {
                if creatable, !trimmed.isEmpty, !results.contains(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                    // Campo cinza de adicionar, sem o texto azul de link. O rótulo de acessibilidade fica explícito: os testes
                    // de interface separam este botão dos resultados pelo começo "Adicionar".
                    Button {
                        onSelect(SuggestOption(id: "new:\(trimmed)", label: trimmed, sublabel: "Novo"))
                    } label: {
                        Label("Adicionar “\(trimmed)”", systemImage: "plus")
                    }
                    .orvyaAddField()
                    .accessibilityLabel("Adicionar “\(trimmed)”")
                    .accessibilityIdentifier("matters.suggest.create")
                }
                if let error {
                    ErrorStateView(error: error) { await search() }
                        .listRowBackground(Color.clear)
                } else if results.isEmpty && !loading && !(creatable && !trimmed.isEmpty) {
                    EmptyStateView(title: trimmed.isEmpty ? "Digite para buscar" : "Nenhum resultado", systemImage: "magnifyingglass")
                        .listRowBackground(Color.clear)
                }
                ForEach(results.filter { !exclude.contains($0.id) }) { option in
                    Button {
                        onSelect(option)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label).foregroundStyle(Color.orvyaInk)
                            if let sub = option.sublabel, !sub.isEmpty {
                                Text(sub).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                            }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .overlay { if loading && results.isEmpty { ProgressView() } }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar")
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await search()
        }
    }

    private func search() async {
        loading = true
        defer { loading = false }
        do {
            results = try await LookupService(client: session.client).suggest(type, query: trimmed, limit: 20)
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }
}

/// Membro do escritório (responsável): mostra o nome e abre o `MemberPicker`.
struct MatterMemberField: View {
    let title: String
    @Binding var userId: String?
    var identifier = "matters.member"

    @Environment(SessionStore.self) var session
    @State var members: [MemberLookup] = []
    @State var selection: Set<String> = []

    var body: some View {
        NavigationLink {
            MemberPicker(title: title, selection: $selection, single: true)
        } label: {
            LabeledContent(title) {
                Text(name ?? "Selecionar")
                    .foregroundStyle(name == nil ? Color.graphite : Color.orvyaInk)
            }
        }
        .accessibilityIdentifier(identifier)
        .onAppear { selection = userId.map { [$0] } ?? [] }
        .onChange(of: selection) { _, new in
            if let first = new.first, first != userId { userId = first }
        }
        .task {
            if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] }
        }
    }

    private var name: String? {
        guard let userId else { return nil }
        if userId == session.me?.user.id { return session.me?.user.name }
        return members.first { $0.userId == userId }?.name
    }
}

/// Valor em reais digitado ("1.234,56") ⇄ string decimal da API.
struct MatterMoneyField: View {
    let title: String
    @Binding var text: String
    var identifier: String?

    var body: some View {
        LabeledContent(title) {
            TextField("R$ 0,00", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(identifier ?? "matters.money")
        }
    }

    /// Texto para o campo a partir da API ("1500.5" → "1.500,50").
    static func text(_ api: String?) -> String {
        guard let api, !api.isEmpty else { return "" }
        return BR.money(api).replacingOccurrences(of: "R$", with: "").trimmingCharacters(in: .whitespaces)
    }

    /// Valor para a API (vazio → nil).
    static func api(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : BR.parseMoney(text)
    }
}

/// Data opcional com chave "Informar".
struct MatterOptionalDateField: View {
    let title: String
    @Binding var date: LocalDate?

    var body: some View {
        Toggle(title, isOn: Binding(get: { date != nil }, set: { on in date = on ? (date ?? .today) : nil }))
        if let current = date {
            DatePicker(title, selection: Binding(get: { current.localDate }, set: { date = matterLocalDate($0) }), displayedComponents: .date)
                .labelsHidden()
                .environment(\.locale, BR.locale)
        }
    }
}

/// Selo de situação do processo.
struct MatterStatusBadges: View {
    let status: String
    let important: Bool

    var body: some View {
        HStack(spacing: 6) {
            StatusBadge(text: status == "ACTIVE" ? "Ativo" : "Encerrado", tone: status == "ACTIVE" ? .success : .neutral)
            if important { StatusBadge(text: "Importante", tone: .danger) }
        }
    }
}

/// Texto do andamento/registro com "Ler mais" quando passa de 4 linhas. O corte é medido na largura e no tamanho de letra
/// da tela (Dynamic Type), não só pela contagem de caracteres: texto cortado sempre tem o botão, e texto que cabe não
/// mostra um "Ler mais" que não abre nada. A estimativa pelo tamanho vale só até a primeira medida (evita que a linha
/// mude de altura logo depois de aparecer na rolagem).
struct MatterExpandableText: View {
    let text: String
    var font: Font = .orvya(.subheadline)
    var color: Color = .orvyaInk
    var expanded = false

    @State var open = false
    /// Altura do texto exibido (com o limite de 4 linhas) e do texto inteiro, na mesma largura.
    @State private var shownHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    private var truncated: Bool {
        guard shownHeight > 0, fullHeight > 0 else { return text.count > 180 || text.split(separator: "\n").count > 4 }
        return fullHeight > shownHeight + 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(font)
                .foregroundStyle(color)
                .lineLimit(open || expanded ? nil : 4)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                // Largura da linha inteira: o texto escondido abaixo é medido exatamente na mesma largura.
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    GeometryReader { shown in
                        Color.clear
                            .onChange(of: shown.size.height, initial: true) { _, height in shownHeight = height }
                    }
                }
                .background(alignment: .topLeading) {
                    // O mesmo texto sem limite de linhas, invisível (não aparece nem recebe toques): a altura dele diz se
                    // as 4 linhas cortam o texto.
                    Text(text)
                        .font(font)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hidden()
                        .accessibilityHidden(true)
                        .background {
                            GeometryReader { full in
                                Color.clear
                                    .onChange(of: full.size.height, initial: true) { _, height in fullHeight = height }
                            }
                        }
                }
            if !expanded, open || truncated {
                // .borderless: só o botão responde ao toque, sem disputar com a linha da lista.
                Button { open.toggle() } label: {
                    Text(open ? "Ler menos" : "Ler mais")
                        .font(.orvya(.footnote, weight: .medium))
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

/// Conflito de versão (409): mensagem padrão do processo.
let matterVersionConflictMessage = "O processo foi alterado por outra pessoa. Os dados foram recarregados: revise e salve novamente."
