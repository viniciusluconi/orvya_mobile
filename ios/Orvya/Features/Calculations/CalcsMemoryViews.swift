import OrvyaKit
import SwiftUI

// Resultado, memória de cálculo e parâmetros da planilha de débitos (o mesmo modelo `CalcSheet` do PDF e do web),
// em cartões no lugar da tabela larga.

/// Resumo do resultado: subtotais, honorários, art. 523, custas, ajuste livre e o total geral.
struct CalcsResultView: View {
    let sheet: CalcSheet

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.lg) {
            OSectionCard("Resumo", icon: .listOl) {
                VStack(spacing: 0) {
                    ForEach(Array(sheet.summary.enumerated()), id: \.offset) { index, line in
                        if index > 0 { ODivider() }
                        summaryRow(line)
                    }
                }
            }
            .accessibilityIdentifier("calculations.resumo")
            OSectionCard("Totais das parcelas", icon: .table) {
                VStack(spacing: 0) {
                    ForEach(Array(numericColumns.enumerated()), id: \.offset) { index, column in
                        if index > 0 { ODivider() }
                        CalcsValueRow(column.label, "R$ \(sheet.totals[column.key] ?? "—")", emphasis: column.key == "total")
                    }
                }
            }
            CalcsNotesView(notes: sheet.notes)
        }
    }

    private var numericColumns: [CalcSheetColumn] { sheet.columns.filter(\.numeric) }

    private func summaryRow(_ line: CalcSummaryLine) -> some View {
        let total = line.emphasis == "total"
        let text = line.sign.isEmpty ? line.value : "\(line.sign) \(line.value)"
        return HStack(alignment: .firstTextBaseline, spacing: OSpace.md) {
            Text(line.label)
                .font(total ? .oHeadline : (line.emphasis == "subtotal" ? .oSubheadlineMedium : .oSubheadline))
                .foregroundStyle(line.emphasis == "normal" ? Color.oTextMuted : Color.oText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: OSpace.sm)
            Text(text)
                .font(total ? .inter(17, .bold, relativeTo: .headline) : (line.emphasis == "subtotal" ? .oCalloutMedium : .oCallout))
                .monospacedDigit()
                .foregroundStyle(total ? Color.oPrimaryText : Color.oText)
        }
        .padding(.vertical, total ? OSpace.md : 7)
        .accessibilityElement(children: .combine)
    }
}

/// Memória de cálculo: uma parcela por cartão, com a correção, os juros, a multa e o total, e a memória do índice.
struct CalcsMemoryView: View {
    let sheet: CalcSheet
    @State private var expanded: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack {
                Text("\(sheet.vertical.count) \(sheet.vertical.count == 1 ? "parcela" : "parcelas")").oOverlineText()
                Spacer()
                OTextLink(allExpanded ? "Recolher todas" : "Expandir todas") {
                    withAnimation(.easeOut(duration: 0.2)) {
                        expanded = allExpanded ? [] : Set(sheet.vertical.indices)
                    }
                }
                .font(.oFootnoteMedium)
            }
            ForEach(Array(sheet.vertical.enumerated()), id: \.offset) { index, block in
                CalcsMemoryBlock(block: block, row: index < sheet.rows.count ? sheet.rows[index] : nil,
                                 isExpanded: Binding(get: { expanded.contains(index) },
                                                     set: { if $0 { expanded.insert(index) } else { expanded.remove(index) } }))
            }
            CalcsNotesView(notes: sheet.notes)
        }
        .accessibilityIdentifier("calculations.memoria.lista")
    }

    private var allExpanded: Bool { !sheet.vertical.isEmpty && expanded.count == sheet.vertical.count }
}

private struct CalcsMemoryBlock: View {
    let block: CalcVerticalBlock
    let row: CalcSheetRow?
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                    IconView(isExpanded ? .angleDown : .angleRight, size: 14).foregroundStyle(Color.oTextMuted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.title).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2)
                        if row?.isFuture == true {
                            Text("Vencimento posterior à atualização").font(.oCaption).foregroundStyle(Color.oWarning)
                        } else if row?.isPayment == true {
                            Text("Pagamento ou abatimento").font(.oCaption).foregroundStyle(Color.oSuccess)
                        }
                    }
                    Spacer(minLength: OSpace.sm)
                    Text(block.lines.last?.value ?? "")
                        .font(.oSubheadlineMedium)
                        .monospacedDigit()
                        .foregroundStyle(row?.isPayment == true ? Color.oSuccess : Color.oText)
                }
                .padding(.vertical, OSpace.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Recolher" : "Expandir")
            if isExpanded {
                ODivider()
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(block.lines.enumerated()), id: \.offset) { _, line in
                        CalcsValueRow(line.label, line.sign.isEmpty ? line.value : "\(line.sign) \(line.value)",
                                      emphasis: line.label == "Total da parcela")
                    }
                    ForEach(Array((row?.memo ?? []).enumerated()), id: \.offset) { _, memo in
                        Text(memo)
                            .font(.oCaption)
                            .foregroundStyle(Color.oTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    }
                }
                .padding(.vertical, OSpace.sm)
            }
        }
        .padding(.horizontal, OSpace.lg)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
    }
}

/// Parâmetros do cálculo (cabeçalho da planilha) e as parcelas informadas.
struct CalcsParamsView: View {
    let input: CalcInput
    let sheet: CalcSheet?
    let current: CalcInput

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.lg) {
            OSectionCard(sheet == nil ? "Parâmetros" : "Planilha de débitos judiciais", icon: .slidersH) {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    ForEach(Array(headerLines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if sheet != nil && input != current {
                OBanner("O cálculo foi editado depois do último cálculo. Recalcule para atualizar o resultado.", tone: .warning)
            }
            OSectionCard("Parcelas, pagamentos e custas", icon: .listUl) {
                VStack(spacing: 0) {
                    ForEach(Array(current.items.enumerated()), id: \.offset) { index, item in
                        if index > 0 { ODivider() }
                        itemRow(item, number: index + 1)
                    }
                }
            }
        }
    }

    private var headerLines: [String] {
        if let sheet { return sheet.headerLines }
        var lines = [
            "Data de atualização: \(CalcFormat.date(current.updateDate))",
            "Índice de correção: \(CalcCatalog.indexLabel(current.index))\(current.deflate ? " (com deflação)" : "")",
            CalcSheetBuilder.interestHeader(current.interest),
        ]
        if CalcDecimal.isPositive(current.penalty.percent) { lines.append("Multa: \(CalcDecimal.formatPct(current.penalty.percent))%") }
        if CalcDecimal.isPositive(current.attorneyFee.value) {
            lines.append(current.attorneyFee.type == "FIXED"
                ? "Honorários: valor fixo de \(CalcDecimal.formatBRL(current.attorneyFee.value))"
                : "Honorários: \(CalcDecimal.formatPct(current.attorneyFee.value))%")
        }
        if let label = CalcCatalog.article523.first(where: { $0.value == current.article523 && $0.value != "NONE" })?.label {
            lines.append("Art. 523, §1º, do CPC: \(label.lowercased())")
        }
        return lines
    }

    private func itemRow(_ item: CalcItemInput, number: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(number). \(item.description.isEmpty ? (item.kind == "COST" ? "Custas" : "Parcela") : item.description)")
                    .font(.oCallout)
                    .foregroundStyle(Color.oText)
                Text([item.date.map { BR.date($0) } ?? "Sem data", item.kind == "COST" ? "Custas" : nil,
                      item.interestFrom.map { "juros desde \(BR.date($0))" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.oCaption)
                    .foregroundStyle(Color.oTextMuted)
            }
            Spacer(minLength: OSpace.sm)
            Text(item.value.map { BR.money($0) } ?? "—")
                .font(.oSubheadline)
                .monospacedDigit()
                .foregroundStyle(CalcDecimal.isNegative(item.value ?? "0") ? Color.oSuccess : Color.oText)
        }
        .padding(.vertical, OSpace.sm)
    }
}

/// Notas e rodapé da planilha.
private struct CalcsNotesView: View {
    let notes: [String]

    var body: some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
