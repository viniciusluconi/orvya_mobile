import Foundation

/// Ícones das ações do app (SF Symbols), um por ação, para a mesma ação ter o mesmo desenho em todas as telas: listas,
/// menus, folhas de ações, deslizar e barras. Ícones de dados e de navegação continuam junto das telas.
enum OrvyaIcon {
    /// Editar (registro, valor, item): o quadro com o lápis, mais legível que o lápis sozinho.
    static let edit = "square.and.pencil"
    /// Concluir, marcar como paga ou recebida, encerrar.
    static let complete = "checkmark.circle"
    /// Reabrir, reativar ou desfazer a conclusão.
    static let reopen = "arrow.uturn.backward.circle"
    /// Entrar na seleção em lote.
    static let select = "checkmark.circle"
    /// Marcar como lida (uma ou todas).
    static let markRead = "envelope.open"
    /// Marcar como não lida (uma ou todas).
    static let markUnread = "envelope.badge"
    /// Marcar como importante.
    static let important = "star"
    /// Tirar a marca de importante.
    static let unimportant = "star.slash"
    /// Alterar a prioridade.
    static let priority = "flag"
    /// Reagendar ou alterar a data.
    static let reschedule = "calendar.badge.clock"
    /// Alterar o responsável.
    static let responsible = "person.crop.circle.badge.checkmark"
    /// Quem criou ou registrou.
    static let createdBy = "person.crop.circle"
    /// Adicionar uma anotação.
    static let addNote = "note.text.badge.plus"
    /// Duplicar.
    static let duplicate = "plus.square.on.square"
    /// Copiar texto ou número.
    static let copy = "doc.on.doc"
    /// Excluir.
    static let delete = "trash"
    /// Demais opções dentro de listas e menus. Na barra do topo, o botão "Mais" usa o `ellipsis` do sistema, que no
    /// iOS 26 já vem no círculo de vidro.
    static let more = "ellipsis.circle"
    /// Filtros.
    static let filter = "line.3.horizontal.decrease"
    /// Detalhes do registro.
    static let details = "info.circle"
    /// Enviar para assinatura eletrônica.
    static let signature = "signature"
}
