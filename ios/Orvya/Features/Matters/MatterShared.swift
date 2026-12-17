import OrvyaKit
import SwiftUI

// Peças compartilhadas pelas telas de Processos: ação com retorno, selos, ícone do vínculo com o tribunal, texto que
// expande e o campo de busca que aceita um nome novo (partes, qualificações e classe).

// MARK: - Ação com retorno

/// Executa uma ação do processo e mostra o toast de sucesso ou o erro. Devolve se deu certo.
@MainActor
@discardableResult
func mattersRun(_ toasts: ToastCenter, success: String?, _ work: () async throws -> Void) async -> Bool {
    do {
        try await work()
        if let success { toasts.success(success) }
        return true
    } catch APIError.cancelled {
        return false
    } catch is CancellationError {
        return false
    } catch {
        toasts.error(error)
        return false
    }
}

/// Textos repetidos nas telas de processo.
enum MattersTexts {
    static let deleteMessage = "Esta operação irá excluir o processo, prazos e audiências vinculados e as demais informações dele. Os participantes das atividades serão avisados. Contatos e atendimentos serão mantidos; documentos e processos apensados serão desvinculados. Não é possível desfazer. Não é possível excluir processos com lançamentos financeiros vinculados."
    static let closeMessage = "O processo será marcado como encerrado. As atividades abertas, incluindo prazos e audiências, continuam pendentes. Honorários com alerta de êxito serão sinalizados aos responsáveis."
    static let linkMessage = "Os andamentos deste processo passam a ser buscados automaticamente. O monitoramento usa uma vaga por CNJ distinto."
    static let unlinkMessage = "O acompanhamento automático deste processo e de suas instâncias será interrompido. Os andamentos já importados e as atividades cadastradas serão preservados."
    static let versionConflict = "Este processo foi alterado por outra pessoa enquanto você editava. Os dados foram atualizados; revise e salve novamente."

    /// Dias sem andamento, pela data civil.
    static func idleDays(_ last: Date?, timeZone: TimeZone) -> Int {
        guard let last else { return 0 }
        let from = LocalDate(last, timeZone: timeZone).utcDate
        let today = LocalDate(Date(), timeZone: timeZone).utcDate
        return Int((today.timeIntervalSince(from) / 86_400).rounded())
    }

    /// Valor em reais da API ("1234.56"), ou nil quando vazio ou zero.
    static func moneyOrNil(_ value: String?) -> String? {
        guard let value, let d = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")), d != 0 else { return nil }
        return value
    }
}

// MARK: - Selos e ícones

/// Ícone do vínculo com o tribunal (o Wi-Fi do web): verde vinculado, âmbar com problema.
struct MattersMonitorIcon: View {
    let monitored: Bool
    let status: String?
    var size: CGFloat = 16
    var showsOff = false

    var body: some View {
        let state = MatterLabels.monitorState(monitored: monitored, status: status)
        Group {
            switch state {
            case .active:
                IconView(.wifi, size: size).foregroundStyle(Color.oSuccess)
            case .problem:
                IconView(.wifi1, size: size).foregroundStyle(Color.oWarning)
            case .off:
                if showsOff { IconView(.wifiSlash, size: size).foregroundStyle(Color.oTextSubtle) }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(MatterLabels.monitorDescription(monitored: monitored, status: status))
    }
}

/// Selos de situação do processo (encerrado, importante, extrajudicial, parado).
struct MattersStatusBadges: View {
    let status: String
    let isImportant: Bool
    let isCase: Bool
    var idleDays = 0
    var showsActive = false

    var body: some View {
        HStack(spacing: 6) {
            if status == "CLOSED" {
                OBadge("Encerrado", tone: .neutral)
            } else if showsActive {
                OBadge("Ativo", tone: .success)
            }
            if isImportant { OBadge("Importante", tone: .danger) }
            if isCase { OBadge("Extrajudicial", tone: .primary, style: .outline) }
            if status == "ACTIVE", idleDays >= 30 { OBadge("Parado há \(idleDays) dias", tone: .warning) }
        }
    }
}

/// Rótulo de `Menu` no desenho do `OChip` com a seta "˅": ficha branca com contorno; no azul claro quando há filtro.
struct MattersMenuChipLabel: View {
    let title: String
    var icon: OIcon?
    var isSelected = false

    init(_ title: String, icon: OIcon? = nil, isSelected: Bool = false) {
        self.title = title
        self.icon = icon
        self.isSelected = isSelected
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon { IconView(icon, size: 12) }
            Text(title).font(.oSubheadline).lineLimit(1)
            IconView(.angleDown, size: 12)
        }
        .foregroundStyle(isSelected ? Color.oPrimaryText : Color.oText)
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(Capsule().fill(isSelected ? Color.oPrimarySoft : Color.oSurface))
        .overlay(Capsule().strokeBorder(isSelected ? Color.oPrimary.opacity(0.6) : Color.oBorder, lineWidth: 1))
        .contentShape(Capsule())
    }
}

/// Texto longo que abre com "Ler mais".
struct MattersExpandableText: View {
    let text: String
    var color: Color = .oText
    var lineLimit = 5
    @State private var expanded = false

    init(text: String, color: Color = .oText, lineLimit: Int = 5) {
        self.text = text
        self.color = color
        self.lineLimit = lineLimit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.oSubheadline)
                .foregroundStyle(color)
                .lineLimit(expanded ? nil : lineLimit)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if isLong {
                Button(expanded ? "Ver menos" : "Ler mais") {
                    withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
                }
                .font(.oFootnoteMedium)
                .foregroundStyle(Color.oPrimaryText)
                .buttonStyle(.plain)
            }
        }
    }

    private var isLong: Bool {
        text.count > 280 || text.split(separator: "\n").count > lineLimit
    }
}

// MARK: - Busca com nome novo

/// Opção de uma busca que aceita criar: `id` nulo quando a pessoa digitou um nome novo.
struct MattersPickOption: Hashable, Sendable {
    var id: String?
    var label: String
    var sublabel: String?
    var kind: String?
    var oppositeId: String?

    init(id: String?, label: String, sublabel: String? = nil, kind: String? = nil, oppositeId: String? = nil) {
        self.id = id
        self.label = label
        self.sublabel = sublabel
        self.kind = kind
        self.oppositeId = oppositeId
    }

    init(_ option: SuggestOption) {
        id = option.id
        label = option.label
        sublabel = option.sublabel
        kind = option.kind
        oppositeId = option.oppositeId
    }

    var isNew: Bool { id == nil }
}

/// Campo no desenho dos campos do web que abre a busca em `/suggest`, com "Adicionar “nome”" quando `allowsCreate`.
struct MattersPickField: View {
    let label: String?
    let type: SuggestType
    @Binding var selection: MattersPickOption?
    var placeholder = "Selecione"
    var allowsCreate = false
    var required = false
    var error: String?
    var identifier: String?
    @State private var showPicker = false

    init(label: String?, type: SuggestType, selection: Binding<MattersPickOption?>, placeholder: String = "Selecione", allowsCreate: Bool = false,
         required: Bool = false, error: String? = nil, identifier: String? = nil) {
        self.label = label
        self.type = type
        _selection = selection
        self.placeholder = placeholder
        self.allowsCreate = allowsCreate
        self.required = required
        self.error = error
        self.identifier = identifier
    }

    var body: some View {
        OFieldFrame(label: label, required: required, error: error) {
            HStack {
                Button { showPicker = true } label: {
                    HStack(spacing: 6) {
                        Text(selection?.label ?? placeholder)
                            .font(.oCallout)
                            .foregroundStyle(selection == nil ? Color.oTextSubtle : Color.oText)
                            .lineLimit(1)
                        if selection?.isNew == true {
                            OBadge("Novo", tone: .primary)
                        }
                        Spacer(minLength: 4)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier ?? "")
                .accessibilityLabel(label ?? placeholder)
                .accessibilityValue(selection?.label ?? "")
                if selection != nil {
                    Button { selection = nil } label: { IconView(.timesCircle, size: 16).foregroundStyle(Color.oTextSubtle) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Limpar \(label ?? "")")
                } else {
                    IconView(.search, size: 16).foregroundStyle(Color.oTextMuted)
                }
            }
        }
        .sheet(isPresented: $showPicker) {
            MattersSuggestSheet(title: label ?? placeholder, type: type, allowsCreate: allowsCreate) { picked in
                selection = picked
            }
        }
    }
}

/// Folha de busca que aceita um nome novo.
struct MattersSuggestSheet: View {
    let title: String
    let type: SuggestType
    var allowsCreate = false
    var excludeId: String?
    let onPick: (MattersPickOption) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var query = ""
    @State private var results: [SuggestOption] = []
    @State private var loading = false
    @State private var failed: Error? = nil

    init(title: String, type: SuggestType, allowsCreate: Bool = false, excludeId: String? = nil, onPick: @escaping (MattersPickOption) -> Void) {
        self.title = title
        self.type = type
        self.allowsCreate = allowsCreate
        self.excludeId = excludeId
        self.onPick = onPick
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                OSearchField(text: $query, placeholder: "Digite para pesquisar", identifier: "matters.suggest.search")
                    .padding(OSpace.page)
                content
            }
            .oScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
            }
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                await search()
            }
        }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var showsCreate: Bool {
        allowsCreate && !trimmed.isEmpty && !results.contains { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    @ViewBuilder
    private var content: some View {
        if loading && results.isEmpty && !showsCreate {
            OLoadingView()
        } else if let failed, results.isEmpty, !showsCreate {
            OErrorState(error: failed) { await search() }
        } else if results.isEmpty && !showsCreate {
            OEmptyState(icon: .search, title: trimmed.isEmpty ? "Pesquise pelo nome" : "Nenhum resultado",
                        message: trimmed.isEmpty ? nil : "Tente outro termo.")
        } else {
            List {
                if showsCreate {
                    Button {
                        onPick(MattersPickOption(id: nil, label: trimmed))
                        dismiss()
                    } label: {
                        HStack(spacing: OSpace.md) {
                            IconView(.plus, size: 16).foregroundStyle(Color.oPrimaryText)
                            Text("Adicionar “\(trimmed)”").font(.oCalloutMedium).foregroundStyle(Color.oPrimaryText)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, OSpace.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.oSurface)
                    .accessibilityIdentifier("matters.suggest.create")
                }
                ForEach(results.filter { $0.id != excludeId }) { option in
                    Button {
                        onPick(MattersPickOption(option))
                        dismiss()
                    } label: {
                        OListRow(option.label, subtitle: option.sublabel)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.oSurface)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .listRowSeparatorTint(Color.oBorderSubtle)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func search() async {
        loading = true
        defer { loading = false }
        do {
            results = try await LookupService(client: session.client).suggest(type, query: trimmed, limit: 20)
            failed = nil
        } catch is CancellationError {
        } catch APIError.cancelled {
        } catch {
            failed = error
        }
    }
}

// MARK: - Seleção de membros com equipes (responsável)

/// Responsável do processo: pessoa ou equipe do escritório (`/suggest?type=responsible`).
struct MattersResponsibleField: View {
    let label: String
    @Binding var selection: MattersPickOption?
    var required = false
    var error: String?

    var body: some View {
        MattersPickField(label: label, type: .responsible, selection: $selection, placeholder: "Usuário ou equipe",
                          required: required, error: error, identifier: "matters.form.responsavel")
    }
}
