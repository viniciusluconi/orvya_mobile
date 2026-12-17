import OrvyaKit
import SwiftUI

/// Caixa de mensagem do Assistente, como a do app de referência: um cartão branco arredondado solto sobre o fundo, com o
/// texto em cima (até 6 linhas) e, embaixo, o "+" (citar um item, habilidades, análise profunda) à esquerda e
/// enviar/parar à direita. Os itens citados ficam em pílulas acima da caixa; a habilidade e a análise profunda, dentro
/// dela. Avisos de conexão e de créditos ficam acima; o aviso de que a IA pode errar, embaixo.
struct AssistantComposer: View {
    @Bindable var model: AssistantChatModel
    var focused: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            AssistantComposerNotices(model: model)
            AssistantScopeBar(model: model)
            AssistantInputBox(model: model, focused: focused)
            Text(AssistantText.disclaimer)
                .font(.oMicro)
                .foregroundStyle(Color.oTextMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, OSpace.page)
        .padding(.top, OSpace.sm)
        .padding(.bottom, OSpace.sm)
        .oReadableWidth()
        .background(Color.oCanvas.ignoresSafeArea(edges: .bottom))
    }
}

/// Avisos acima da caixa: falha da última mensagem, sem créditos, créditos acabando e indisponível.
private struct AssistantComposerNotices: View {
    @Bindable var model: AssistantChatModel

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            if let notice = model.notice {
                AssistantNotice(text: notice, tone: .warning) { model.notice = nil }
                    .accessibilityIdentifier("assistant.notice")
            }
            switch model.access {
            case .blocked:
                OBanner(AssistantText.blockedMessage, tone: .danger, icon: .bolt)
                    .accessibilityIdentifier("assistant.credits.blocked")
            case let .restricted(reason):
                OBanner(reason, title: "O Assistente não pode responder agora", tone: .warning)
            default:
                if let credits = model.status?.credits, credits.low {
                    OBanner("Restam \(CaptainCredits.format(credits.left)) dos \(CaptainCredits.label(credits.total)) do Assistente neste mês. Quando acabarem, ele volta a responder no dia 1º.",
                            tone: .warning, icon: .bolt)
                        .accessibilityIdentifier("assistant.credits.low")
                }
            }
        }
    }
}

/// Itens citados acima da caixa (com o × para tirar e o "+" para citar outro). Sem itens, nada aparece: citar fica
/// no "+" da caixa.
private struct AssistantScopeBar: View {
    @Bindable var model: AssistantChatModel

    var body: some View {
        if !model.mentions.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(model.mentions, id: \.key) { m in
                        AssistantChip(text: m.label, icon: AssistantIcons.mention(m.type), tint: .oText) {
                            model.removeMention(m)
                        }
                        .accessibilityHint(CaptainMention.typeLabel(m.type))
                    }
                    if model.mentions.count < AssistantChatModel.maxMentions {
                        Button { model.showMentions = true } label: {
                            IconView(.plus, size: 12)
                                .foregroundStyle(Color.oText)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.oSurface))
                                .overlay(Circle().strokeBorder(Color.oBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(!model.access.canChat || model.streaming)
                        .accessibilityLabel("Citar outro item")
                    }
                }
                .padding(.vertical, 1)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// A caixa: pílulas, texto, "+" e enviar/parar.
private struct AssistantInputBox: View {
    @Bindable var model: AssistantChatModel
    var focused: FocusState<Bool>.Binding

    private var hasChips: Bool { model.skill != nil || model.deep }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasChips {
                HStack(spacing: 6) {
                    if model.deep {
                        AssistantChip(text: "Análise profunda", icon: .layerGroup) { model.deep = false }
                            .accessibilityIdentifier("assistant.deep.chip")
                    }
                    if let skill = model.skill {
                        AssistantChip(text: "/\(skill.label)", icon: AssistantIcons.skill(skill.id)) { model.skill = nil }
                            .accessibilityIdentifier("assistant.skill.chip")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
            }
            TextField(model.skill?.placeholder ?? "Pergunte qualquer coisa ao Assistente", text: $model.text, axis: .vertical)
                .lineLimit(1...6)
                .font(.oCallout)
                .foregroundStyle(Color.oText)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)
                .focused(focused)
                .disabled(!model.access.canChat)
                .accessibilityLabel("Mensagem para o Assistente")
                .accessibilityIdentifier("assistant.input")
                .onChange(of: model.text) { old, new in textChanged(old: old, new: new) }
            HStack(spacing: 4) {
                AssistantPlusMenu(model: model)
                Spacer(minLength: 0)
                sendButton
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .background {
            RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous)
                .fill(Color.oSurface)
                .onTapGesture { focused.wrappedValue = true }
        }
        .overlay {
            RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous)
                .strokeBorder(Color.oBorder, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    /// "@" digitado no fim abre a busca de itens; "/" no começo abre as habilidades, como no web.
    private func textChanged(old: String, new: String) {
        if new.count == old.count + 1, new.hasSuffix("@"), model.mentions.count < AssistantChatModel.maxMentions {
            model.text.removeLast()
            model.showMentions = true
        } else if old.isEmpty, new == "/", !model.skills.isEmpty {
            model.text = ""
            model.showSkills = true
        }
    }

    @ViewBuilder private var sendButton: some View {
        if model.streaming {
            Button { model.stop() } label: {
                IconView(.square, size: 12)
                    .foregroundStyle(Color.oSurface)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.oText))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Parar a resposta")
            .accessibilityIdentifier("assistant.stop")
        } else {
            Button { model.send() } label: {
                IconView(.arrowUp, size: 16)
                    .foregroundStyle(model.canSend ? Color.oSurface : Color.oTextMuted)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(model.canSend ? Color.oText : Color.oSubtle))
            }
            .buttonStyle(.plain)
            .disabled(!model.canSend)
            .accessibilityLabel("Enviar")
            .accessibilityIdentifier("assistant.send")
        }
    }
}

/// O "+": citar um item (@), usar uma habilidade (/) e a análise profunda.
private struct AssistantPlusMenu: View {
    @Bindable var model: AssistantChatModel

    var body: some View {
        Menu {
            Button { model.showMentions = true } label: { Label("Citar um item do Orvya", icon: .link) }
                .disabled(model.mentions.count >= AssistantChatModel.maxMentions)
            Button { model.showSkills = true } label: { Label("Usar uma habilidade", icon: .sparkles) }
                .disabled(model.skills.isEmpty)
            Button { model.deep.toggle() } label: {
                Label(model.deep ? "Desligar a análise profunda" : "Análise profunda", icon: .layerGroup)
            }
        } label: {
            IconView(.plus, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 34, height: 34)
                .background(Circle().strokeBorder(Color.oBorder, lineWidth: 1))
                .contentShape(Circle())
        }
        .disabled(!model.access.canChat || model.streaming)
        .accessibilityLabel("Mais opções")
        .accessibilityHint("Citar um item do Orvya, usar uma habilidade ou ligar a análise profunda")
        .accessibilityIdentifier("assistant.more")
    }
}

// MARK: - Citar um item (@)

/// Busca de itens do escritório para citar com @ (processo, contato, atividade, documento e publicação).
struct AssistantMentionPicker: View {
    let types: [String]
    let preferredType: String?
    let pick: (CaptainMention) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var type = ""
    @State private var results: [CaptainMention]?
    @State private var error: Error?

    private var typeOptions: [(String, String)] {
        [("", "Todos")] + types.map { ($0, CaptainMention.typeLabel($0)) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                OSearchField(text: $query, placeholder: "Buscar no Orvya", identifier: "assistant.mention.search")
                    .padding(.horizontal, OSpace.page)
                    .padding(.top, OSpace.sm)
                OChips(selection: $type, options: typeOptions)
                resultList
            }
            .oScreenBackground()
            .navigationTitle("Citar um item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }
                }
            }
            .task(id: "\(type)|\(query)") {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await search()
            }
            .onAppear {
                if let preferredType, types.contains(preferredType), type.isEmpty { type = preferredType }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private var resultList: some View {
        if let results {
            if results.isEmpty {
                OEmptyState(icon: .search, title: "Nada encontrado", message: "Busque pelo nome, número do processo ou cliente.")
            } else {
                List(results, id: \.key) { m in
                    Button {
                        pick(m)
                        dismiss()
                    } label: {
                        AssistantMentionRow(mention: m)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.oSurface)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                    .accessibilityIdentifier("assistant.mention.item")
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Color.oCanvas)
            }
        } else if let error {
            OErrorState(error: error) { await search() }
        } else {
            OSkeletonList(rows: 5)
                .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                .padding(OSpace.page)
            Spacer()
        }
    }

    private func search() async {
        do {
            results = try await CaptainService(client: session.client).mentions(query: query.nilIfBlank, type: type.nilIfBlank)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
            results = nil
        }
    }
}

private struct AssistantMentionRow: View {
    let mention: CaptainMention

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconView(AssistantIcons.mention(mention.type), size: 16).foregroundStyle(Color.oTextMuted)
            VStack(alignment: .leading, spacing: 2) {
                Text(mention.label).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                Text([CaptainMention.typeLabel(mention.type), mention.sublabel?.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                    .font(.oCaption)
                    .foregroundStyle(Color.oTextMuted)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Habilidades (/)

/// Folha "Habilidades": no topo o modo de resposta (análise profunda) e depois as habilidades do `/` liberadas para a
/// pessoa, por grupo, com o ícone, o nome e o que cada uma faz. Tocar escolhe e fecha.
struct AssistantSkillsSheet: View {
    let skills: [CaptainSkill]
    let deep: Bool
    let toggleDeep: () -> Void
    let pick: (CaptainSkill) -> Void
    @Environment(\.dismiss) private var dismiss

    private var groups: [String] {
        var seen: [String] = []
        for s in skills where !seen.contains(s.group) { seen.append(s.group) }
        return seen
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        toggleDeep()
                        dismiss()
                    } label: {
                        AssistantSkillRow(icon: .layerGroup, title: "Análise profunda",
                                          detail: "Resposta mais cuidadosa, para casos que pedem análise detalhada. Gasta mais créditos.",
                                          selected: deep)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(deep ? [.isButton, .isSelected] : .isButton)
                    .listRowBackground(Color.oSurface)
                } header: {
                    Text("Modo de resposta").font(.oFootnote).foregroundStyle(Color.oTextMuted).textCase(nil)
                }
                ForEach(groups, id: \.self) { group in
                    Section {
                        ForEach(skills.filter { $0.group == group }) { s in
                            Button {
                                pick(s)
                                dismiss()
                            } label: {
                                AssistantSkillRow(icon: AssistantIcons.skill(s.id), title: s.label, detail: s.description, selected: false)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.oSurface)
                            .accessibilityIdentifier("assistant.skill")
                        }
                    } header: {
                        Text(group).font(.oFootnote).foregroundStyle(Color.oTextMuted).textCase(nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .oScreenBackground()
            .navigationTitle("Habilidades")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }
                }
            }
        }
    }
}

private struct AssistantSkillRow: View {
    let icon: OIcon
    let title: String
    let detail: String
    let selected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconView(icon, size: 16).foregroundStyle(Color.oTextMuted).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.oHeadline).foregroundStyle(Color.oText)
                Text(detail).font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if selected {
                IconView(.check, size: 16).foregroundStyle(Color.oCaptain)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
