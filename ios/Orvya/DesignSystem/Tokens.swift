import SwiftUI
import UIKit

// Tokens do web (frontend/packages/tokens/tokens.json, bloco `identity`): primária #2781F6 (identity-deep, a do
// botão primário e dos links), texto #333333, grafite #666666, linhas #CCCCCC, névoa #F0F0F0, status e cores das
// atividades, com o par do tema escuro do web (fundo navy #141414, superfícies grafite, primária "sky" #82B6FA).

extension UIColor {
    /// Cor com par claro/escuro em hexadecimal (0xRRGGBB).
    static func dynamic(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }
    }

    static var oBackground: UIColor { dynamic(0xFFFFFF, 0x141414) }
    static var oSurface: UIColor { dynamic(0xFFFFFF, 0x34363D) }
    static var oText: UIColor { dynamic(0x333333, 0xFFFFFF) }
    static var oTextMuted: UIColor { dynamic(0x666666, 0xB3B3B3) }
    static var oBorder: UIColor { dynamic(0xCCCCCC, 0x6D6E74) }
    static var oBorderSubtle: UIColor { dynamic(0xF0F0F0, 0x4A4C52) }
    static var oPrimary: UIColor { dynamic(0x2781F6, 0x82B6FA) }
}

extension Color {
    // Marca e ações
    /// Azul primário do Orvya (identity-deep #2781F6; no escuro, o "sky" #82B6FA do web).
    static let oPrimary = Color(uiColor: .oPrimary)
    /// Texto sobre a primária (branco; navy no escuro).
    static let oOnPrimary = Color(uiColor: .dynamic(0xFFFFFF, 0x141414))
    /// Links e textos em azul.
    static let oPrimaryText = Color(uiColor: .dynamic(0x2781F6, 0x82B6FA))
    /// Fundo azul claro (primary-50): item ativo do menu, seleção, destaques.
    static let oPrimarySoft = Color(uiColor: .dynamic(0xEEF5FE, 0x113961))
    /// Azul 100: contadores do menu e dias marcados.
    static let oPrimary100 = Color(uiColor: .dynamic(0xDAEAFD, 0x1B4A7A))
    /// Navy do web (#141414): cabeçalhos escuros, audiências.
    static let oNavy = Color(uiColor: .dynamic(0x141414, 0xFFFFFF))

    // Superfícies
    static let oBackground = Color(uiColor: .oBackground)
    /// Cartões, folhas e menus.
    static let oSurface = Color(uiColor: .oSurface)
    /// Fundo do menu lateral e das áreas secundárias (cinza muito claro).
    static let oSidebar = Color(uiColor: .dynamic(0xFFFFFF, 0x34363D))
    /// Cinza névoa (#F0F0F0): botões secundários, chips, campos de busca.
    static let oSubtle = Color(uiColor: .dynamic(0xF0F0F0, 0x4A4C52))
    /// Fundo dos campos (#F5F5F5).
    static let oField = Color(uiColor: .dynamic(0xF5F5F5, 0x4A4C52))
    /// Fundo agrupado das telas de lista/detalhe (cinza bem claro atrás dos cartões).
    static let oCanvas = Color(uiColor: .dynamic(0xF5F5F5, 0x141414))
    /// Bordas de campos e cartões (#CCCCCC).
    static let oBorder = Color(uiColor: .oBorder)
    /// Separadores de listas (#F0F0F0 → um pouco mais visível no branco).
    static let oBorderSubtle = Color(uiColor: .oBorderSubtle)
    /// Véu sobre o conteúdo quando o menu lateral está aberto.
    static let oOverlay = Color(uiColor: .dynamic(0x2B2B2B, 0x000000, alpha: 0.7))

    // Texto
    static let oText = Color(uiColor: .oText)
    static let oTextMuted = Color(uiColor: .oTextMuted)
    static let oTextSubtle = Color(uiColor: .dynamic(0x8A8A8A, 0xB3B3B3))
    /// Texto dos botões secundários e dos contadores (secondary-foreground, neutral-700 #4D4D4D).
    static let oTextSecondary = Color(uiColor: .dynamic(0x4D4D4D, 0xFFFFFF))

    // Status
    static let oSuccess = Color(uiColor: .dynamic(0x067D4D, 0x4CC38A))
    static let oSuccessSoft = Color(uiColor: .dynamic(0xE3F3EA, 0x0B3E2C))
    static let oSuccessText = Color(uiColor: .dynamic(0x046A41, 0x7FD8AA))
    static let oWarning = Color(uiColor: .dynamic(0xA24E00, 0xFFB56F))
    static let oWarningSoft = Color(uiColor: .dynamic(0xFFE6CF, 0x4A2A0A))
    static let oWarningText = Color(uiColor: .dynamic(0x874100, 0xFFCD9F))
    static let oDanger = Color(uiColor: .dynamic(0xBA3630, 0xE36B63))
    static let oDangerSoft = Color(uiColor: .dynamic(0xFBE7E5, 0x4D2E36))
    static let oDangerText = Color(uiColor: .dynamic(0xA82E28, 0xF0A39C))
    /// Estrela de importante (priority-gold).
    static let oGold = Color(uiColor: .dynamic(0xF5B000, 0xFFC21A))

    // Assistente (Captain) e marcas
    static let oCaptain = Color(uiColor: .dynamic(0x2781F6, 0x579DF8))
    static let oCaptainSoft = Color(uiColor: .dynamic(0xEEF5FE, 0x15284A))
    static let oCaptainGlow = Color(uiColor: .dynamic(0x7FD4FF, 0x9EDFFF))
    static let oODSign = Color(uiColor: .dynamic(0x2F4BE3, 0x8A9CF5))
    static let oWhatsApp = Color(uiColor: .dynamic(0x25D366, 0x25D366))
}

/// Espaçamentos (escala `space` do web).
enum OSpace {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
    /// Margem lateral das telas.
    static let page: CGFloat = 16
}

/// Raios (identity.radius-*): selos 4, controles e superfícies 8, botões em pílula.
enum ORadius {
    static let badge: CGFloat = 2
    static let control: CGFloat = 8
    /// Cartões e grupos de linhas sobre o fundo cinza (cantos mais redondos, como os apps nativos de referência).
    static let surface: CGFloat = 12
    static let sheet: CGFloat = 16
}

/// Medidas fixas do layout.
enum OSize {
    /// Altura dos botões e campos (control-h do web, um pouco maior para o toque).
    static let control: CGFloat = 38
    static let controlSmall: CGFloat = 31
    static let controlLarge: CGFloat = 44
    /// Largura do menu lateral no iPhone (fração da tela, limitada).
    static let drawerMaxWidth: CGFloat = 300
    /// Largura do menu fixo no iPad (sidebar-w do web).
    static let sidebarWidth: CGFloat = 240
    /// Largura máxima do conteúdo em tela larga (form-w/modal do web).
    static let readable: CGFloat = 760
}

/// Tom semântico usado por selos, avisos, contadores e indicadores.
enum OTone: Sendable, Hashable {
    case primary, neutral, success, warning, danger, captain, navy

    var color: Color {
        switch self {
        case .primary: .oPrimary
        case .neutral: .oTextMuted
        case .success: .oSuccess
        case .warning: .oWarning
        case .danger: .oDanger
        case .captain: .oCaptain
        case .navy: .oNavy
        }
    }

    /// Texto sobre o fundo suave do tom.
    var text: Color {
        switch self {
        case .primary: .oPrimaryText
        case .neutral: .oTextMuted
        case .success: .oSuccessText
        case .warning: .oWarningText
        case .danger: .oDangerText
        case .captain: .oCaptain
        case .navy: .oNavy
        }
    }

    var soft: Color {
        switch self {
        case .primary: .oPrimarySoft
        case .neutral: .oSubtle
        case .success: .oSuccessSoft
        case .warning: .oWarningSoft
        case .danger: .oDangerSoft
        case .captain: .oCaptainSoft
        case .navy: .oSubtle
        }
    }
}
