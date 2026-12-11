package net.orvya.core.nav

import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf

/**
 * Abas do escritório, no padrão do app iOS: Agenda (a de abertura), Processos, Publicações (com o recurso e a permissão),
 * Notificações e Menu.
 */
enum class AppTab(val title: String, val icon: String) {
    AGENDA("Agenda", "calendar"),
    MATTERS("Processos", "folder"),
    PUBLICATIONS("Publicações", "doc.text"),
    ALERTS("Notificações", "bell"),
    MENU("Menu", "square.grid.2x2");

    val raw: String get() = when (this) {
        AGENDA -> "agenda"
        MATTERS -> "matters"
        PUBLICATIONS -> "publications"
        ALERTS -> "alerts"
        MENU -> "menu"
    }
}

/** Módulos do escritório (os do menu da web): Agenda, Processos e Publicações têm aba; os demais ficam no Menu. */
enum class AppDestination(val module: String, val title: String, val icon: String) {
    MATTERS("matters", "Processos", "folder"),
    AGENDA("agenda", "Agenda", "calendar"),
    PUBLICATIONS("publications", "Publicações", "doc.text"),
    CONTACTS("contacts", "Contatos", "person.2"),
    CONSULTATIONS("consultations", "Atendimentos", "bubble.left.and.text.bubble.right"),
    DOCUMENTS("documents", "Documentos", "doc.on.doc"),
    LAWSUIT_SEARCH("lawsuitSearch", "Monitor de buscas", "binoculars"),
    ODSIGN("odsign", "Assinaturas eletrônicas", "signature"),
    FINANCIAL("financial", "Financeiro", "dollarsign"),
    CHARGES("charges", "Cobranças", "qrcode"),
    HONORARIES("honoraries", "Honorários e despesas", "dollarsign"),
    CALCULATIONS("calculations", "Cálculos", "function"),
    CAPTAIN("captain", "Captain", "sparkles"),
    REPORTS("reports", "Relatórios", "chart.bar.doc.horizontal"),
    DASHBOARDS("dashboards", "Painéis", "chart.line.uptrend.xyaxis"),
    ADMIN("admin", "Configurações", "gearshape"),
    PLAN("plan", "Plano de uso", "gauge.with.dots.needle.33percent");

    /** Aba que mostra o módulo (os demais abrem em folha). */
    val tab: AppTab? get() = when (this) {
        AGENDA -> AppTab.AGENDA
        MATTERS -> AppTab.MATTERS
        PUBLICATIONS -> AppTab.PUBLICATIONS
        else -> null
    }

    companion object {
        fun from(module: String): AppDestination? = when (module) {
            // A Área de trabalho (Início) saiu do app: os links dela abrem a Agenda.
            "workspace", "activities", "calendar" -> AGENDA
            "lawsuit-search" -> LAWSUIT_SEARCH
            // A Análise com IA saiu do servidor em 01/12/2026: links antigos abrem o Captain, que ficou no lugar dela.
            "ai-analysis", "analise-ia" -> CAPTAIN
            else -> entries.firstOrNull { it.module == module }
        }
    }
}

/** Destinos navegáveis a partir de links do Orvya (`/app/...`), notificações e telas internas. */
sealed class AppRoute {
    data class Matter(val id: String, val tab: String? = null, val movementId: String? = null) : AppRoute()
    data class Activity(val id: String) : AppRoute()
    data class Contact(val id: String) : AppRoute()
    data class Publication(val id: String) : AppRoute()
    data class Document(val id: String) : AppRoute()
    data class Consultation(val id: String) : AppRoute()
    data class Charge(val id: String) : AppRoute()
    data class Calculation(val id: String) : AppRoute()
    /**
     * Chat do Captain: a conversa guardada (`chatId`) ou, sem ele, uma conversa nova, em branco (as guardadas ficam em
     * "Conversas", no topo dela). `skill`, `mention` e `draft` preparam a conversa nova ("Perguntar ao Captain" e "Explicar
     * ao cliente" dos detalhes); nada é enviado sem a pessoa tocar em Enviar.
     */
    data class Captain(
        val chatId: String? = null,
        val skill: String? = null,
        val mention: CaptainMention? = null,
        val draft: String? = null,
        val newChat: Boolean = false,
    ) : AppRoute()
    data class Invoice(val id: String) : AppRoute()
    /** Formulário de atividade já preenchido (propostas do Captain): `type` DEADLINE, TASK, HEARING ou EVENT. */
    data class ActivityDraft(
        val type: String,
        val title: String,
        val titleItemId: String? = null,
        val date: String? = null,
        val time: String? = null,
        val matterId: String? = null,
        val matterTitle: String? = null,
        val description: String? = null,
    ) : AppRoute()
    /** Um módulo (`matters`, `contacts`, `profile`, `search`, `accountDeletion`...). */
    data class Module(val name: String) : AppRoute()
}

/** Item do Orvya citado com @ numa conversa do Captain (`type`: matter, contact, activity, document, publication). */
data class CaptainMention(val type: String, val id: String, val label: String)

/** Como uma rota abre a partir da tela atual: nas raízes das abas, em folha; dentro de uma folha, empilhada nela. */
enum class RoutePresentation { SHEET, PUSH }

/** Folha aberta sobre as abas (um módulo do Menu ou um registro), com a própria pilha. */
class RouteSheet(val route: AppRoute) {
    val stack = NavStack()
}

/**
 * Navegação central, no padrão do app iOS: a aba atual com a pilha de cada aba e, por cima, a folha da rota aberta (módulos do
 * Menu, registros, links e notificações) com a pilha dela. Traduz os links da web.
 */
@Stable
class AppRouter {
    var tab by mutableStateOf(AppTab.AGENDA)
        private set
    private val stacks = mutableStateMapOf<AppTab, NavStack>()
    /** Abas mostradas para a pessoa (Publicações só com o recurso no plano e a permissão). */
    var availableTabs by mutableStateOf(AppTab.entries.toSet())
    /** Folha da rota aberta sobre as abas. */
    var sheet by mutableStateOf<RouteSheet?>(null)
    /** A Pesquisa global, em tela inteira, com a própria pilha; nunca fica aberta junto com uma folha. */
    var fullScreen by mutableStateOf<RouteSheet?>(null)
    /** Rota pedida por notificação/link antes de a sessão abrir. */
    var pending by mutableStateOf<AppRoute?>(null)
    /** Toques repetidos na aba atual (a tela pode rolar ao topo). */
    var reselectCount by mutableStateOf(0)
        private set

    fun stack(tab: AppTab): NavStack = stacks.getOrPut(tab) { NavStack() }

    fun reset() {
        stacks.clear()
        tab = AppTab.AGENDA
        sheet = null
        fullScreen = null
    }

    /** Toque numa aba: tocar na aba atual volta à raiz dela. */
    fun select(tab: AppTab) {
        if (this.tab == tab) {
            stack(tab).popToRoot()
            reselectCount++
        }
        this.tab = tab
    }

    /** Abre a rota em folha sobre as abas; um módulo com aba (Agenda, Processos, Publicações, Notificações) abre a aba. */
    fun present(route: AppRoute) {
        if (route is AppRoute.Module) {
            val t = tabFor(route.name)
            if (t != null && t in availableTabs) {
                sheet = null
                fullScreen = null
                stack(t).popToRoot()
                tab = t
                return
            }
        }
        when {
            route == AppRoute.Module("search") -> {
                val s = sheet
                if (s != null) s.stack.push(route) else fullScreen = RouteSheet(route)
            }
            fullScreen != null -> fullScreen!!.stack.push(route)
            else -> sheet = RouteSheet(route)
        }
    }

    /** Empilha a rota na folha (ou na Pesquisa em tela inteira) aberta; sem nenhuma, abre a rota em folha. */
    fun push(route: AppRoute) {
        val target = sheet ?: fullScreen
        if (target != null) target.stack.push(route) else present(route)
    }

    /** Links e notificações: a rota abre em folha (ou na aba do módulo). */
    fun navigate(route: AppRoute) = present(route)

    fun closeSheet() { sheet = null }
    fun closeFullScreen() { fullScreen = null }

    /** Abre o `link` de um aviso (`/app/matters/{id}?tab=events&movementId=...`) ou um endereço do Orvya. */
    fun open(link: String) {
        val uri = runCatching { Uri.parse(link) }.getOrNull() ?: return
        routeFromPath(uri.path ?: return, uri.encodedQuery)?.let { navigate(it) }
    }

    companion object {
        /** Aba de um módulo (`matters`, `agenda`, `alerts`...); os demais módulos não têm aba. */
        fun tabFor(name: String): AppTab? = if (name == "alerts") AppTab.ALERTS else AppDestination.from(name)?.tab

        fun routeFromPath(path: String, query: String?): AppRoute? {
            val parts = path.split("/").filter { it.isNotEmpty() }
            val appIndex = parts.indexOf("app").takeIf { it >= 0 } ?: (if (parts.firstOrNull() == "matters") -1 else return null)
            val rest = parts.drop(appIndex + 1)
            val items = (query ?: "").split("&").filter { it.contains("=") }.associate {
                val (k, v) = it.split("=", limit = 2)
                Uri.decode(k) to Uri.decode(v)
            }
            fun q(name: String) = items[name]
            val first = rest.firstOrNull() ?: return null
            // Fora do app: listas de tarefas, workflows e integrações.
            if (first in listOf("workflows", "integrations")) return null
            if (first == "workspace" && (q("activityId") ?: q("activity")) == null) return null
            val id = rest.getOrNull(1)
            return when (first) {
                "matters" -> when {
                    id != null && id != "new" && id != "history" -> AppRoute.Matter(id, q("tab"), q("movementId"))
                    q("activityId") != null -> AppRoute.Activity(q("activityId")!!)
                    else -> AppRoute.Module("matters")
                }
                "activities", "agenda", "calendar", "workspace" -> {
                    val a = q("activityId") ?: q("activity")
                    when {
                        a != null -> AppRoute.Activity(a)
                        first == "activities" && id != null -> AppRoute.Activity(id)
                        else -> AppRoute.Module(first)
                    }
                }
                "contacts" -> id?.let { AppRoute.Contact(it) } ?: AppRoute.Module("contacts")
                "publications" -> if (id != null && id != "settings") AppRoute.Publication(id) else AppRoute.Module("publications")
                "documents" -> id?.let { AppRoute.Document(it) } ?: AppRoute.Module("documents")
                "consultations" -> id?.let { AppRoute.Consultation(it) } ?: AppRoute.Module("consultations")
                "charges" -> id?.let { AppRoute.Charge(it) } ?: AppRoute.Module("charges")
                "calculations" -> id?.let { AppRoute.Calculation(it) } ?: AppRoute.Module("calculations")
                "captain" -> AppRoute.Captain(chatId = id)
                "ai-analysis", "analise-ia" -> AppRoute.Captain()
                else -> AppRoute.Module(first)
            }
        }
    }
}

val LocalRouter = staticCompositionLocalOf<AppRouter> { error("AppRouter não fornecido") }

/** Como `RouteLink` abre rotas aqui: `SHEET` nas pilhas das abas, `PUSH` dentro das folhas. */
val LocalRoutePresentation = staticCompositionLocalOf { RoutePresentation.SHEET }

/**
 * Conteúdo de cada rota, fornecido pelo módulo `:app` (o `RouteDestination` do iOS): assim um módulo abre telas de outro
 * só pela rota, sem depender dele.
 */
val LocalRouteContent = staticCompositionLocalOf<@Composable (AppRoute) -> Unit> { { } }
