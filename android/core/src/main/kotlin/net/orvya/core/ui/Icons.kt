@file:Suppress("DEPRECATION")

package net.orvya.core.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material.icons.filled.Send
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.*
import androidx.compose.ui.graphics.vector.ImageVector

/**
 * Ícones das ações do app, um por ação, para a mesma ação ter o mesmo desenho em todas as telas (o `OrvyaIcon` do iOS).
 * Os nomes guardam o SF Symbol do iPhone; o desenho é o equivalente do Material (contorno).
 */
object OrvyaIcon {
    /** Editar (registro, valor, item). */
    const val edit = "square.and.pencil"
    /** Concluir, marcar como paga ou recebida, encerrar. */
    const val complete = "checkmark.circle"
    /** Reabrir, reativar ou desfazer a conclusão. */
    const val reopen = "arrow.uturn.backward.circle"
    /** Entrar na seleção em lote. */
    const val select = "checkmark.circle"
    const val markRead = "envelope.open"
    const val markUnread = "envelope.badge"
    const val important = "star"
    const val unimportant = "star.slash"
    const val priority = "flag"
    const val reschedule = "calendar.badge.clock"
    const val responsible = "person.crop.circle.badge.checkmark"
    const val createdBy = "person.crop.circle"
    const val addNote = "note.text.badge.plus"
    const val duplicate = "plus.square.on.square"
    const val copy = "doc.on.doc"
    const val delete = "trash"
    /** Demais opções dentro de listas e menus; na barra do topo, o "…" (`ellipsis`). */
    const val more = "ellipsis.circle"
    const val filter = "line.3.horizontal.decrease"
    const val details = "info.circle"
    const val signature = "signature"
}

/**
 * Desenho Material equivalente a um SF Symbol do app iOS. Assim a tela portada usa o mesmo nome do iPhone:
 * `Icon(sfIcon("square.and.pencil"), ...)`. Nomes desconhecidos caem num equivalente pelo prefixo e, por fim, num círculo.
 */
fun sfIcon(name: String): ImageVector = SF_ICONS[name] ?: fallback(name)

private fun fallback(name: String): ImageVector {
    val base = name.removeSuffix(".fill").removeSuffix(".circle").removeSuffix(".square")
    SF_ICONS[base]?.let { return it }
    val head = name.substringBefore('.')
    SF_ICONS[head]?.let { return it }
    return when {
        name.startsWith("doc") -> Icons.Outlined.Description
        name.startsWith("person") -> Icons.Outlined.Person
        name.startsWith("calendar") -> Icons.Outlined.CalendarToday
        name.startsWith("chart") -> Icons.Outlined.BarChart
        name.startsWith("arrow") -> Icons.Outlined.ArrowForward
        name.startsWith("folder") -> Icons.Outlined.Folder
        name.startsWith("bell") -> Icons.Outlined.Notifications
        name.startsWith("envelope") -> Icons.Outlined.Email
        name.startsWith("lock") -> Icons.Outlined.Lock
        name.startsWith("exclamationmark") -> Icons.Outlined.WarningAmber
        name.startsWith("checkmark") -> Icons.Outlined.CheckCircle
        name.startsWith("xmark") -> Icons.Outlined.Close
        name.startsWith("square.and.arrow") -> Icons.Outlined.Share
        else -> Icons.Outlined.Circle
    }
}

private val SF_ICONS: Map<String, ImageVector> = mapOf(
    // Navegação e barras
    "plus" to Icons.Outlined.Add,
    "plus.circle" to Icons.Outlined.AddCircleOutline,
    "plus.circle.fill" to Icons.Outlined.AddCircle,
    "minus" to Icons.Outlined.Remove,
    "magnifyingglass" to Icons.Outlined.Search,
    "xmark" to Icons.Outlined.Close,
    "xmark.circle" to Icons.Outlined.Cancel,
    "xmark.circle.fill" to Icons.Filled.Cancel,
    "xmark.octagon" to Icons.Outlined.Report,
    "chevron.right" to Icons.Outlined.ChevronRight,
    "chevron.left" to Icons.Outlined.ChevronLeft,
    "chevron.backward" to Icons.Outlined.ChevronLeft,
    "chevron.forward" to Icons.Outlined.ChevronRight,
    "chevron.up" to Icons.Outlined.KeyboardArrowUp,
    "chevron.down" to Icons.Outlined.KeyboardArrowDown,
    "chevron.up.chevron.down" to Icons.Outlined.UnfoldMore,
    "ellipsis" to Icons.Outlined.MoreHoriz,
    "ellipsis.circle" to Icons.Outlined.MoreHoriz,
    "line.3.horizontal.decrease" to Icons.Outlined.FilterList,
    "line.3.horizontal.decrease.circle" to Icons.Outlined.FilterList,
    "line.3.horizontal" to Icons.Outlined.Menu,
    "square.grid.2x2" to Icons.Outlined.GridView,
    "arrow.clockwise" to Icons.Outlined.Refresh,
    "arrow.counterclockwise" to Icons.Outlined.Replay,
    "arrow.up" to Icons.Outlined.ArrowUpward,
    "arrow.down" to Icons.Outlined.ArrowDownward,
    "arrow.left" to Icons.Outlined.ArrowBack,
    "arrow.right" to Icons.Outlined.ArrowForward,
    "arrow.up.right" to Icons.Outlined.NorthEast,
    "arrow.down.left" to Icons.Outlined.SouthWest,
    "arrow.up.right.square" to Icons.Outlined.OpenInNew,
    "arrow.up.forward.square" to Icons.Outlined.OpenInNew,
    "arrow.up.forward.app" to Icons.Outlined.OpenInNew,
    "arrow.uturn.backward" to Icons.Outlined.Undo,
    "arrow.uturn.backward.circle" to Icons.Outlined.Replay,
    "arrow.triangle.2.circlepath" to Icons.Outlined.Sync,
    "arrow.left.arrow.right" to Icons.Outlined.SwapHoriz,
    "arrow.up.arrow.down" to Icons.Outlined.SwapVert,
    "arrow.triangle.merge" to Icons.Outlined.MergeType,
    "arrow.triangle.branch" to Icons.Outlined.CallSplit,
    "arrow.down.doc" to Icons.Outlined.FileDownload,
    "arrow.down.circle" to Icons.Outlined.Download,
    "arrow.up.circle" to Icons.Outlined.Upload,
    "repeat" to Icons.Outlined.Repeat,
    "rectangle.portrait.and.arrow.right" to Icons.Outlined.Logout,
    "square.and.arrow.up" to Icons.Outlined.Share,
    "square.and.arrow.down" to Icons.Outlined.Download,
    "safari" to Icons.Outlined.Explore,
    "link" to Icons.Outlined.Link,
    "link.badge.plus" to Icons.Outlined.AddLink,
    // Estados
    "checkmark" to Icons.Outlined.Check,
    "checkmark.circle" to Icons.Outlined.CheckCircle,
    "checkmark.circle.fill" to Icons.Filled.CheckCircle,
    "checkmark.seal" to Icons.Outlined.Verified,
    "checkmark.seal.fill" to Icons.Outlined.Verified,
    "checkmark.shield" to Icons.Outlined.VerifiedUser,
    "circle" to Icons.Outlined.Circle,
    "largecircle.fill.circle" to Icons.Outlined.RadioButtonChecked,
    "exclamationmark" to Icons.Outlined.PriorityHigh,
    "exclamationmark.triangle" to Icons.Outlined.WarningAmber,
    "exclamationmark.triangle.fill" to Icons.Outlined.Warning,
    "exclamationmark.circle" to Icons.Outlined.ErrorOutline,
    "exclamationmark.icloud" to Icons.Outlined.CloudOff,
    "exclamationmark.bubble" to Icons.Outlined.Feedback,
    "info" to Icons.Outlined.Info,
    "info.circle" to Icons.Outlined.Info,
    "info.circle.fill" to Icons.Outlined.Info,
    "questionmark.circle" to Icons.Outlined.HelpOutline,
    "questionmark.folder" to Icons.Outlined.FolderOff,
    "lock" to Icons.Outlined.Lock,
    "lock.fill" to Icons.Filled.Lock,
    "lock.open" to Icons.Outlined.LockOpen,
    "nosign" to Icons.Outlined.Block,
    "wifi" to Icons.Outlined.Wifi,
    "wifi.slash" to Icons.Outlined.WifiOff,
    "tray" to Icons.Outlined.Inbox,
    "tray.full" to Icons.Outlined.Inbox,
    "hourglass" to Icons.Outlined.HourglassEmpty,
    "pause" to Icons.Outlined.Pause,
    "pause.circle" to Icons.Outlined.PauseCircle,
    "play" to Icons.Outlined.PlayArrow,
    "play.circle" to Icons.Filled.PlayCircle,
    "play.rectangle.fill" to Icons.Filled.SmartDisplay,
    "stop" to Icons.Outlined.Stop,
    "eye" to Icons.Outlined.Visibility,
    "eye.slash" to Icons.Outlined.VisibilityOff,
    "star" to Icons.Outlined.StarOutline,
    "star.fill" to Icons.Filled.Star,
    "star.slash" to Icons.Outlined.StarBorder,
    "flag" to Icons.Outlined.Flag,
    "flag.fill" to Icons.Outlined.Flag,
    "hand.raised" to Icons.Outlined.PanTool,
    "sparkles" to Icons.Outlined.AutoAwesome,
    "wand.and.stars" to Icons.Outlined.AutoFixHigh,
    "sun.max" to Icons.Outlined.WbSunny,
    "moon" to Icons.Outlined.DarkMode,
    "bolt" to Icons.Outlined.Bolt,
    "testtube.2" to Icons.Outlined.Science,
    "function" to Icons.Outlined.Functions,
    "curlybraces" to Icons.Outlined.DataObject,
    "chevron.left.forwardslash.chevron.right" to Icons.Outlined.Code,
    "gauge.with.dots.needle.33percent" to Icons.Outlined.Speed,
    "dot.radiowaves.left.and.right" to Icons.Outlined.Sensors,
    "faceid" to Icons.Outlined.Face,
    "touchid" to Icons.Outlined.Fingerprint,
    // Documentos e arquivos
    "doc" to Icons.Outlined.InsertDriveFile,
    "doc.fill" to Icons.Outlined.InsertDriveFile,
    "doc.text" to Icons.Outlined.Description,
    "doc.text.fill" to Icons.Outlined.Description,
    "doc.richtext" to Icons.Outlined.Article,
    "doc.plaintext" to Icons.Outlined.Article,
    "doc.on.doc" to Icons.Outlined.ContentCopy,
    "doc.badge.plus" to Icons.Outlined.NoteAdd,
    "doc.badge.gearshape" to Icons.Outlined.SettingsApplications,
    "doc.badge.clock" to Icons.Outlined.PendingActions,
    "doc.badge.arrow.up" to Icons.Outlined.UploadFile,
    "doc.viewfinder" to Icons.Outlined.DocumentScanner,
    "doc.text.magnifyingglass" to Icons.Outlined.FindInPage,
    "doc.zipper" to Icons.Outlined.FolderZip,
    "folder" to Icons.Outlined.Folder,
    "folder.fill" to Icons.Outlined.Folder,
    "folder.badge.plus" to Icons.Outlined.CreateNewFolder,
    "archivebox" to Icons.Outlined.Archive,
    "paperclip" to Icons.Outlined.AttachFile,
    "printer" to Icons.Outlined.Print,
    "newspaper" to Icons.Outlined.Newspaper,
    "book" to Icons.Outlined.MenuBook,
    "book.closed" to Icons.Outlined.Book,
    "books.vertical" to Icons.Outlined.LibraryBooks,
    "note.text" to Icons.Outlined.StickyNote2,
    "note.text.badge.plus" to Icons.Outlined.NoteAdd,
    "text.badge.plus" to Icons.Outlined.PostAdd,
    "text.bubble" to Icons.Outlined.Comment,
    "text.alignleft" to Icons.Outlined.FormatAlignLeft,
    "quote.opening" to Icons.Outlined.FormatQuote,
    "list.bullet" to Icons.Outlined.FormatListBulleted,
    "list.bullet.rectangle" to Icons.Outlined.ListAlt,
    "list.bullet.rectangle.portrait" to Icons.Outlined.ListAlt,
    "list.number" to Icons.Outlined.FormatListNumbered,
    "checklist" to Icons.Outlined.Checklist,
    "tablecells" to Icons.Outlined.TableChart,
    "square.stack.3d.up" to Icons.Outlined.Layers,
    // Análise profunda do Captain (o "layer-group" do web; no iPhone, square.3.layers.3d).
    "square.3.layers.3d" to Icons.Outlined.Layers,
    "rectangle.on.rectangle" to Icons.Outlined.FilterNone,
    "plus.square.on.square" to Icons.Outlined.LibraryAdd,
    "square.and.pencil" to Icons.Outlined.EditNote,
    "pencil" to Icons.Outlined.Edit,
    "at" to Icons.Outlined.AlternateEmail,
    "pin" to Icons.Outlined.PushPin,
    "stop.circle" to Icons.Outlined.StopCircle,
    "pencil.and.outline" to Icons.Outlined.BorderColor,
    "signature" to Icons.Outlined.Draw,
    "photo" to Icons.Outlined.Image,
    "photo.on.rectangle" to Icons.Outlined.PhotoLibrary,
    "camera" to Icons.Outlined.PhotoCamera,
    "video" to Icons.Outlined.Videocam,
    "mic" to Icons.Outlined.Mic,
    "qrcode" to Icons.Outlined.QrCode2,
    "barcode" to Icons.Outlined.QrCodeScanner,
    "tag" to Icons.Outlined.LocalOffer,
    "trash" to Icons.Outlined.Delete,
    "trash.slash" to Icons.Outlined.RestoreFromTrash,
    // Pessoas
    "person" to Icons.Outlined.Person,
    "person.fill" to Icons.Filled.Person,
    "person.circle" to Icons.Outlined.AccountCircle,
    "person.crop.circle" to Icons.Outlined.AccountCircle,
    "person.crop.circle.badge.checkmark" to Icons.Outlined.AssignmentInd,
    "person.crop.circle.badge.plus" to Icons.Outlined.PersonAddAlt,
    "person.crop.circle.badge.xmark" to Icons.Outlined.PersonRemove,
    "person.crop.rectangle" to Icons.Outlined.Badge,
    "person.text.rectangle" to Icons.Outlined.ContactPage,
    "person.badge.plus" to Icons.Outlined.PersonAdd,
    "person.badge.key" to Icons.Outlined.VpnKey,
    "person.badge.shield.checkmark" to Icons.Outlined.AdminPanelSettings,
    "person.fill.xmark" to Icons.Outlined.PersonOff,
    "person.fill.checkmark" to Icons.Outlined.HowToReg,
    "person.2" to Icons.Outlined.People,
    "person.wave.2" to Icons.Outlined.RecordVoiceOver,
    "person.2.fill" to Icons.Outlined.People,
    "person.3" to Icons.Outlined.Groups,
    "person.3.fill" to Icons.Outlined.Groups,
    "figure.stand" to Icons.Outlined.Accessibility,
    // Comunicação
    "envelope" to Icons.Outlined.Email,
    "envelope.fill" to Icons.Outlined.Email,
    "envelope.open" to Icons.Outlined.Drafts,
    "envelope.badge" to Icons.Outlined.MarkEmailUnread,
    "paperplane" to Icons.Outlined.Send,
    "paperplane.fill" to Icons.Filled.Send,
    "phone" to Icons.Outlined.Phone,
    "phone.fill" to Icons.Outlined.Phone,
    "message" to Icons.Outlined.Message,
    "message.fill" to Icons.Outlined.Message,
    "bubble.left" to Icons.Outlined.ChatBubbleOutline,
    "bubble.left.and.bubble.right" to Icons.Outlined.Forum,
    "bubble.left.and.text.bubble.right" to Icons.Outlined.Forum,
    "megaphone" to Icons.Outlined.Campaign,
    "bell" to Icons.Outlined.Notifications,
    "bell.fill" to Icons.Filled.Notifications,
    "bell.badge" to Icons.Outlined.NotificationsActive,
    "bell.slash" to Icons.Outlined.NotificationsOff,
    "iphone" to Icons.Outlined.PhoneIphone,
    "desktopcomputer" to Icons.Outlined.Computer,
    "globe" to Icons.Outlined.Language,
    "globe.americas" to Icons.Outlined.Public,
    "mappin.and.ellipse" to Icons.Outlined.Place,
    "mappin" to Icons.Outlined.Place,
    "map" to Icons.Outlined.Map,
    // Agenda e tempo
    "calendar" to Icons.Outlined.CalendarToday,
    "calendar.badge.clock" to Icons.Outlined.EditCalendar,
    "calendar.badge.checkmark" to Icons.Outlined.EventAvailable,
    "calendar.badge.plus" to Icons.Outlined.Event,
    "calendar.badge.exclamationmark" to Icons.Outlined.EventBusy,
    "clock" to Icons.Outlined.Schedule,
    "clock.fill" to Icons.Outlined.Schedule,
    "clock.arrow.circlepath" to Icons.Outlined.History,
    "clock.badge.checkmark" to Icons.Outlined.AlarmOn,
    "alarm" to Icons.Outlined.Alarm,
    "timer" to Icons.Outlined.Timer,
    // Trabalho e finanças
    "briefcase" to Icons.Outlined.Work,
    "building.2" to Icons.Outlined.Business,
    "building.columns" to Icons.Outlined.AccountBalance,
    "banknote" to Icons.Outlined.Payments,
    "creditcard" to Icons.Outlined.CreditCard,
    "dollarsign" to Icons.Outlined.AttachMoney,
    "dollarsign.circle" to Icons.Outlined.MonetizationOn,
    "brazilianrealsign" to Icons.Outlined.AttachMoney,
    "percent" to Icons.Outlined.Percent,
    "cart" to Icons.Outlined.ShoppingCart,
    "chart.bar" to Icons.Outlined.BarChart,
    "chart.bar.xaxis" to Icons.Outlined.BarChart,
    "chart.bar.doc.horizontal" to Icons.Outlined.Assessment,
    "chart.pie" to Icons.Outlined.PieChart,
    "chart.line.uptrend.xyaxis" to Icons.Outlined.TrendingUp,
    "binoculars" to Icons.Outlined.TravelExplore,
    "scalemass" to Icons.Outlined.Balance,
    "hammer" to Icons.Outlined.Gavel,
    "gearshape" to Icons.Outlined.Settings,
    "gearshape.2" to Icons.Outlined.Settings,
    "slider.horizontal.3" to Icons.Outlined.Tune,
    "key" to Icons.Outlined.Key,
    "shield" to Icons.Outlined.Shield,
    "door.left.hand.closed" to Icons.Outlined.MeetingRoom,
    "minus.circle" to Icons.Outlined.RemoveCircleOutline,
    "minus.circle.fill" to Icons.Filled.RemoveCircle,
    "square.and.arrow.down.on.square" to Icons.Outlined.SaveAlt,
)
