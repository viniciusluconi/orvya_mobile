package net.orvya.feature.contacts

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DatePickerDialogView
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldBlock
import net.orvya.core.ui.FilledTextField
import net.orvya.core.ui.FilledValueLabel
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.OrvyaSwitch
import net.orvya.core.ui.SegmentedChoice
import net.orvya.core.ui.TitleField
import net.orvya.core.ui.fieldBackground
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.Contact
import net.orvya.feature.contacts.data.ContactAddress
import net.orvya.feature.contacts.data.ContactDocuments
import net.orvya.feature.contacts.data.ContactEmail
import net.orvya.feature.contacts.data.ContactInput
import net.orvya.feature.contacts.data.ContactLabels
import net.orvya.feature.contacts.data.ContactPhone
import net.orvya.feature.contacts.data.ContactWebsite
import net.orvya.feature.contacts.data.ContactsCEPLookup
import net.orvya.feature.contacts.data.ContactsService
import net.orvya.feature.contacts.data.asLocalDate
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.iso

/**
 * Folha do formulário de contato: enquanto há alterações não salvas, arrastar ou tocar fora não fecha (o
 * `interactiveDismissDisabled` do iOS); o X pergunta antes de descartar.
 */
@Composable
internal fun ContactFormSheet(
    visible: Boolean,
    onDismiss: () -> Unit,
    contactId: String?,
    initialName: String? = null,
    initialIsClient: Boolean = false,
    prefill: ContactInput? = null,
    onSaved: (Contact) -> Unit,
) {
    var locked by remember { mutableStateOf(false) }
    var lastId by remember { mutableStateOf(contactId) }
    var lastPrefill by remember { mutableStateOf(prefill) }
    if (visible) {
        lastId = contactId
        lastPrefill = prefill
    }
    LaunchedEffect(visible) { if (!visible) locked = false }
    OrvyaSheet(visible = visible, onDismiss = onDismiss, dismissEnabled = !locked) {
        ContactFormView(
            contactId = lastId,
            initialName = initialName,
            initialIsClient = initialIsClient,
            prefill = lastPrefill,
            onDirtyChange = { locked = it },
            onClose = onDismiss,
            onSaved = onSaved,
        )
    }
}

private enum class DocKind { CPF, CNPJ }

/** Seções do formulário, na ordem da tela (o erro abre a seção recolhida e a rolagem vai até a primeira com erro). */
private enum class FormSection { HEADER, IDENTIFICATION, CONTACT_PERSON, PHONES, EMAILS, WEBSITES, ADDRESSES, COMPLEMENTARY, OTHER_DOCUMENTS, BANK, COMMENTS, AI }

private val cepLookup = ContactsCEPLookup()

private fun <T> List<T>.replaced(i: Int, f: (T) -> T): List<T> = if (i in indices) toMutableList().also { it[i] = f(it[i]) } else this
private fun <T> List<T>.removedAt(i: Int): List<T> = if (i in indices) toMutableList().also { it.removeAt(i) } else this

/**
 * Formulário de contato PF/PJ (`ContactFormPage` do web), em folha, no padrão do Astrea: o nome em destaque, Tipo e Perfil
 * lado a lado e as seções com o ícone azul separadas por divisórias grossas (identificação, telefones, e-mails, sites,
 * endereços com CEP pelo ViaCEP, dados complementares, outros documentos, conta bancária, comentários e "não usar IA").
 * Fecha pelo X à esquerda; "Adicionar contato" (na edição, "Salvar") fica no botão azul fixo embaixo.
 */
@Composable
internal fun ContactFormView(
    contactId: String?,
    initialName: String? = null,
    initialIsClient: Boolean = false,
    prefill: ContactInput? = null,
    onDirtyChange: (Boolean) -> Unit = {},
    onClose: (() -> Unit)? = null,
    onSaved: (Contact) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val sheetDismiss = rememberDismiss()
    val close = onClose ?: sheetDismiss
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { ContactsService(session.client) }
    val runner = rememberActionRunner()

    var input by remember { mutableStateOf(ContactInput()) }
    var original by remember { mutableStateOf(ContactInput()) }
    var didInit by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(contactId != null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var docKind by remember { mutableStateOf(DocKind.CPF) }
    var localErrors by remember { mutableStateOf(mapOf<String, String>()) }
    var showDiscard by remember { mutableStateOf(false) }
    var showAddresses by remember { mutableStateOf(false) }
    var showComplementary by remember { mutableStateOf(false) }
    var showOtherDocs by remember { mutableStateOf(false) }
    var showBank by remember { mutableStateOf(false) }
    var showComments by remember { mutableStateOf(false) }
    val sectionTops = remember { mutableStateMapOf<FormSection, Int>() }
    val scroll = rememberScrollState()

    val isPerson = input.kind != "COMPANY"
    val dirty = input != original
    LaunchedEffect(dirty, runner.isRunning) { onDirtyChange(dirty || runner.isRunning) }
    BackHandler(enabled = dirty || runner.isRunning) { if (!runner.isRunning) showDiscard = true }

    fun err(path: String): String? = localErrors[path] ?: runner.message(path)
    val hasErrors = localErrors.isNotEmpty() || (runner.error?.fieldMessages?.isNotEmpty() ?: false)

    suspend fun load() {
        if (didInit) return
        if (contactId == null) {
            input = (prefill ?: ContactInput()).let { base ->
                base.copy(name = initialName ?: base.name, isClient = if (prefill == null) initialIsClient else base.isClient)
            }
            original = if (prefill != null) ContactInput(name = initialName ?: "", isClient = initialIsClient) else input
            didInit = true
            return
        }
        loading = true
        try {
            val c = service.get(contactId)
            input = ContactInput.from(c)
            original = input
            docKind = if (c.documents.cnpj.isNullOrEmpty() || !c.documents.cpf.isNullOrEmpty()) (if (c.isPerson) DocKind.CPF else DocKind.CNPJ) else DocKind.CNPJ
            showAddresses = c.addresses.isNotEmpty()
            showComments = !c.comments.isNullOrEmpty()
            didInit = true
            loadError = null
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            loadError = e
        } finally {
            loading = false
        }
    }
    LaunchedEffect(Unit) { load() }

    fun setKind(kind: String) {
        input = input.copy(kind = kind)
        docKind = if (kind == "COMPANY") DocKind.CNPJ else DocKind.CPF
    }

    fun docs(f: (ContactDocuments) -> ContactDocuments) {
        input = input.copy(documents = f(input.documents))
    }

    fun validateLocally() {
        val e = LinkedHashMap<String, String>()
        if (input.name.isBlank()) e["name"] = "Obrigatório"
        input.phones.forEachIndexed { i, p -> if (p.number.isBlank()) e["phones.$i.number"] = "Obrigatório" }
        input.emails.forEachIndexed { i, m -> if (m.address.isBlank()) e["emails.$i.address"] = "Obrigatório" }
        input.websites.forEachIndexed { i, w -> if (w.url.isBlank()) e["websites.$i.url"] = "Obrigatório" }
        input.addresses.forEachIndexed { i, a ->
            listOf("zipCode" to a.zipCode, "street" to a.street, "number" to a.number, "district" to a.district, "city" to a.city,
                "state" to a.state, "country" to a.country).forEach { (key, value) -> if (value.isBlank()) e["addresses.$i.$key"] = "Obrigatório" }
        }
        localErrors = e
    }

    /** Seção da tela em que fica o campo do erro (`path` do servidor, ex. `addresses.0.city` ou `documents.ctps.number`). */
    fun section(path: String): FormSection {
        val parts = path.split(".")
        return when (parts.firstOrNull() ?: "") {
            "name", "kind", "isClient" -> FormSection.HEADER
            "nickname", "birthDate", "treatment", "gender", "maritalStatus", "simplesNacional" -> FormSection.IDENTIFICATION
            "contactPerson", "contactRole" -> if (isPerson) FormSection.IDENTIFICATION else FormSection.CONTACT_PERSON
            "phones" -> FormSection.PHONES
            "emails" -> FormSection.EMAILS
            "websites" -> FormSection.WEBSITES
            "addresses" -> FormSection.ADDRESSES
            // Na pessoa física ficam em "Dados complementares"; na jurídica, os que aparecem ficam na identificação.
            "origin", "economicActivity", "code", "fatherName", "motherName", "nationality", "birthplaceCity", "birthplaceCountry",
            "company", "profession", "isDeceased", "deathDate" -> if (isPerson) FormSection.COMPLEMENTARY else FormSection.IDENTIFICATION
            "documents" -> {
                val block = parts.getOrNull(1) ?: ""
                if (!isPerson || block in listOf("cpf", "cnpj", "rg", "stateRegistration")) FormSection.IDENTIFICATION else FormSection.OTHER_DOCUMENTS
            }
            "bankAccount" -> FormSection.BANK
            "comments" -> FormSection.COMMENTS
            "aiOptOut" -> FormSection.AI
            else -> FormSection.HEADER
        }
    }

    /** Abre as seções recolhidas que têm campo inválido e leva a rolagem até a primeira delas. */
    fun revealErrors() {
        val keys = localErrors.keys + (runner.error?.fieldMessages?.keys ?: emptySet())
        val sections = keys.map { section(it) }.toSet()
        if (FormSection.ADDRESSES in sections) showAddresses = true
        if (FormSection.COMPLEMENTARY in sections) showComplementary = true
        if (FormSection.OTHER_DOCUMENTS in sections) showOtherDocs = true
        if (FormSection.BANK in sections) showBank = true
        if (FormSection.COMMENTS in sections) showComments = true
        if ("documents.cnpj" in keys) docKind = DocKind.CNPJ else if ("documents.cpf" in keys) docKind = DocKind.CPF
        sections.minByOrNull { it.ordinal }?.let { target ->
            scope.launch { scroll.animateScrollTo(sectionTops[target] ?: 0) }
        }
    }

    suspend fun save() {
        validateLocally()
        if (localErrors.isNotEmpty()) {
            revealErrors()
            toasts.error("Revise os campos indicados")
            return
        }
        val body = input
        var saved: Contact? = null
        val ok = runner.run { key ->
            saved = if (contactId != null) {
                service.update(contactId, body)
                service.get(contactId)
            } else {
                service.create(body, key)
            }
        }
        val result = saved
        if (ok && result != null) {
            original = input
            onDirtyChange(false)
            toasts.success(if (contactId == null) "Contato salvo." else "Contato atualizado.")
            onSaved(result)
            close()
        } else {
            runner.error?.let { error ->
                revealErrors()
                toasts.error(if (error.fieldMessages.isEmpty()) error.userMessage else ApiError.VALIDATION_MESSAGE)
            }
        }
    }

    fun fillAddress(i: Int, cep: String) {
        scope.launch {
            val found = cepLookup.lookup(cep) ?: return@launch
            val current = input.addresses.getOrNull(i) ?: return@launch
            if (ContactsMasks.digits(current.zipCode) != ContactsMasks.digits(cep)) return@launch
            input = input.copy(
                addresses = input.addresses.replaced(i) { a ->
                    a.copy(
                        street = a.street.ifEmpty { found.street },
                        district = a.district.ifEmpty { found.district },
                        city = a.city.ifEmpty { found.city },
                        state = a.state.ifEmpty { found.state },
                        country = a.country.ifEmpty { "Brasil" },
                    )
                },
            )
        }
    }

    fun Modifier.track(section: FormSection) = onGloballyPositioned { sectionTops[section] = it.positionInParent().y.toInt() }

    OrvyaScreen(
        title = if (contactId == null) "Adicionar contato" else "Editar contato",
        navigationIcon = NavIcon.None,
        leading = {
            // Fechar só com o ícone, como nas folhas do Astrea; a ação principal fica fixa embaixo.
            TopBarIconButton("xmark", "Fechar", Modifier.testTag("contacts.cancelar"), enabled = !runner.isRunning) {
                if (dirty) showDiscard = true else close()
            }
        },
        // Carregando ou com erro de carga, a ação principal (desabilitada) não aparece.
        bottomBar = if (!loading && loadError == null) ({
            BottomAction(
                if (contactId == null) "Adicionar contato" else "Salvar",
                enabled = !session.contactsReadOnly,
                loading = runner.isRunning,
                testTag = "contacts.salvar",
            ) { scope.launch { save() } }
        }) else null,
    ) {
        when {
            loading -> LoadingStateView()
            loadError != null -> ErrorStateView(loadError!!) { load() }
            else -> Column(
                Modifier.fillMaxSize().verticalScroll(scroll).alpha(if (runner.isRunning) 0.6f else 1f)
                    .padding(horizontal = OrvyaLayout.margin).padding(bottom = 16.dp),
            ) {
                // Cabeçalho: o nome em destaque e, lado a lado, Tipo e Perfil.
                Column(Modifier.track(FormSection.HEADER)) {
                    if (hasErrors) {
                        Spacer(Modifier.padding(top = 12.dp))
                        BannerView("Revise os campos indicados", tone = StatusTone.DANGER, icon = "exclamationmark.triangle")
                    }
                    Column(Modifier.padding(top = 16.dp, bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                        TitleField(
                            label = if (isPerson) "Nome" else "Empresa",
                            placeholder = if (isPerson) "Digite o nome do contato" else "Digite o nome da empresa",
                            value = input.name,
                            // Uma linha só, como o campo do web: a quebra de linha do teclado não entra no nome.
                            onValueChange = { input = input.copy(name = it.replace("\n", "")) },
                            modifier = Modifier.testTag("contacts.form.name"),
                            error = err("name"),
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            ContactMenuPicker(
                                "Tipo", listOf(ChoiceOption("PERSON", "Pessoa física"), ChoiceOption("COMPANY", "Pessoa jurídica")),
                                input.kind, { setKind(it) }, Modifier.weight(1f), testTag = "contacts.form.kind",
                            )
                            ContactMenuPicker(
                                "Perfil", listOf(ChoiceOption(false, "Contato"), ChoiceOption(true, "Cliente")),
                                input.isClient, { input = input.copy(isClient = it) }, Modifier.weight(1f), testTag = "contacts.form.profile",
                            )
                        }
                    }
                }
                OrvyaDivider()

                // Identificação.
                FormBlock(Modifier.track(FormSection.IDENTIFICATION)) {
                    ContactSectionHeader("Identificação", "person.text.rectangle")
                    ContactOptionalField(
                        if (isPerson) "Apelido" else "Nome fantasia", input.nickname, { input = input.copy(nickname = it) },
                        capitalization = KeyboardCapitalization.Words, testTag = "contacts.form.nickname",
                    )
                    if (isPerson) {
                        FieldBlock("Documento") {
                            SegmentedChoice(listOf(ChoiceOption(DocKind.CPF, "CPF"), ChoiceOption(DocKind.CNPJ, "CNPJ")), docKind, { docKind = it })
                        }
                    }
                    if (docKind == DocKind.CPF && isPerson) {
                        ContactOptionalField(
                            "CPF", input.documents.cpf, { v -> docs { it.copy(cpf = v) } }, placeholder = "000.000.000-00",
                            error = err("documents.cpf"), mask = ContactsMasks::cpf, keyboard = KeyboardType.Number, testTag = "contacts.form.cpf",
                        )
                    } else {
                        ContactOptionalField(
                            "CNPJ", input.documents.cnpj, { v -> docs { it.copy(cnpj = v) } }, placeholder = "00.000.000/0000-00",
                            error = err("documents.cnpj"), mask = ContactsMasks::cnpj, keyboard = KeyboardType.Number, testTag = "contacts.form.cnpj",
                        )
                    }
                    if (isPerson) {
                        val rg = input.documents.rg ?: ContactDocuments.RG()
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            ContactOptionalField("RG", rg.number, { v -> docs { it.copy(rg = rg.copy(number = v)) } }, Modifier.weight(1f))
                            ContactOptionalField(
                                "Órgão emissor", rg.issuer, { v -> docs { it.copy(rg = rg.copy(issuer = v)) } }, Modifier.weight(1f),
                                placeholder = "Ex.: SSP/SP", capitalization = KeyboardCapitalization.Characters,
                            )
                        }
                        ContactDateField("Emissão do RG", rg.issuedAt.asLocalDate(), { d -> docs { it.copy(rg = rg.copy(issuedAt = d?.iso)) } })
                        ContactDateField("Nascimento", input.birthDate, { input = input.copy(birthDate = it) }, error = err("birthDate"))
                        OptionalPicker("Tratamento", input.treatment, ContactLabels.treatments) { input = input.copy(treatment = it) }
                        OptionalPicker("Gênero", input.gender, ContactLabels.genders) { input = input.copy(gender = it) }
                        OptionalPicker("Estado civil", input.maritalStatus, ContactLabels.maritalStatuses) { input = input.copy(maritalStatus = it) }
                    } else {
                        ContactOptionalField(
                            "Inscrição estadual", input.documents.stateRegistration, { v -> docs { it.copy(stateRegistration = v) } },
                            placeholder = "Ou ISENTO", capitalization = KeyboardCapitalization.Characters,
                        )
                        ContactOptionalField("Atividade econômica", input.economicActivity, { input = input.copy(economicActivity = it) }, placeholder = "Código CNAE")
                        ContactOptionalField("Código", input.code, { input = input.copy(code = it) }, placeholder = "Código interno")
                        ContactOptionalField("Origem", input.origin, { input = input.copy(origin = it) }, placeholder = "Ex.: indicação, site")
                        ContactToggle("Optante pelo Simples Nacional", input.simplesNacional) { input = input.copy(simplesNacional = it) }
                    }
                }

                // Pessoa de contato da empresa (só na pessoa jurídica).
                if (!isPerson) {
                    OrvyaDivider()
                    FormBlock(Modifier.track(FormSection.CONTACT_PERSON)) {
                        ContactSectionHeader("Contato", "person.crop.circle")
                        ContactOptionalField("Pessoa de contato", input.contactPerson, { input = input.copy(contactPerson = it) }, capitalization = KeyboardCapitalization.Words)
                        ContactOptionalField("Cargo", input.contactRole, { input = input.copy(contactRole = it) })
                    }
                }
                OrvyaDivider()

                // Telefones.
                FormBlock(Modifier.track(FormSection.PHONES)) {
                    ContactSectionHeader("Telefones", "phone")
                    input.phones.forEachIndexed { i, phone ->
                        if (i > 0) OrvyaDivider()
                        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                ContactMenuPicker(
                                    "Tipo", options(ContactLabels.phoneTypes), phone.type ?: "MOBILE_BUSINESS",
                                    { v -> input = input.copy(phones = input.phones.replaced(i) { it.copy(type = v) }) }, Modifier.weight(1f),
                                )
                                RemoveButton("Remover telefone", Modifier.padding(bottom = 4.dp)) { input = input.copy(phones = input.phones.removedAt(i)) }
                            }
                            ContactPlainField(
                                "Número", phone.number,
                                { v -> input = input.copy(phones = input.phones.replaced(i) { it.copy(number = ContactsMasks.phone(v)) }) },
                                placeholder = "(00) 00000-0000", required = true, error = err("phones.$i.number"),
                                keyboard = KeyboardType.Phone, testTag = "contacts.form.phone.$i",
                            )
                            ContactPlainField(
                                "Operadora", phone.carrier ?: "",
                                { v -> input = input.copy(phones = input.phones.replaced(i) { it.copy(carrier = v.ifEmpty { null }) }) },
                            )
                        }
                    }
                    AddFieldButton("Adicionar telefone", "plus", Modifier.testTag("contacts.form.addPhone"), enabled = input.phones.size < 20) {
                        input = input.copy(phones = input.phones + ContactPhone())
                    }
                }
                OrvyaDivider()

                // E-mails.
                FormBlock(Modifier.track(FormSection.EMAILS)) {
                    ContactSectionHeader("E-mails", "envelope")
                    input.emails.forEachIndexed { i, email ->
                        if (i > 0) OrvyaDivider()
                        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                ContactMenuPicker(
                                    "Tipo", options(ContactLabels.emailTypes), email.type ?: "BUSINESS",
                                    { v -> input = input.copy(emails = input.emails.replaced(i) { it.copy(type = v) }) }, Modifier.weight(1f),
                                )
                                RemoveButton("Remover e-mail", Modifier.padding(bottom = 4.dp)) { input = input.copy(emails = input.emails.removedAt(i)) }
                            }
                            ContactPlainField(
                                "E-mail", email.address,
                                { v -> input = input.copy(emails = input.emails.replaced(i) { it.copy(address = v) }) },
                                placeholder = "email@exemplo.com.br", required = true, error = err("emails.$i.address"),
                                keyboard = KeyboardType.Email, capitalization = KeyboardCapitalization.None, testTag = "contacts.form.email.$i",
                            )
                        }
                    }
                    AddFieldButton("Adicionar e-mail", "plus", Modifier.testTag("contacts.form.addEmail"), enabled = input.emails.size < 20) {
                        input = input.copy(emails = input.emails + ContactEmail())
                    }
                }
                OrvyaDivider()

                // Sites.
                FormBlock(Modifier.track(FormSection.WEBSITES)) {
                    ContactSectionHeader("Sites", "globe")
                    input.websites.forEachIndexed { i, site ->
                        FieldBlock("Site", required = true, error = err("websites.$i.url")) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                FilledTextField(
                                    "www.exemplo.com.br", site.url,
                                    { v -> input = input.copy(websites = input.websites.replaced(i) { it.copy(url = v) }) },
                                    Modifier.weight(1f), error = err("websites.$i.url") != null,
                                    keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None,
                                )
                                RemoveButton("Remover site") { input = input.copy(websites = input.websites.removedAt(i)) }
                            }
                        }
                    }
                    AddFieldButton("Adicionar site", "plus", Modifier.testTag("contacts.form.addWebsite"), enabled = input.websites.size < 10) {
                        input = input.copy(websites = input.websites + ContactWebsite())
                    }
                }
                OrvyaDivider()

                // Endereços (recolhível), cada um com o CEP que preenche o resto pelo ViaCEP.
                Collapsible("Endereços", "mappin.and.ellipse", showAddresses, { showAddresses = it }, Modifier.track(FormSection.ADDRESSES)) {
                    input.addresses.forEachIndexed { i, a ->
                        if (i > 0) OrvyaDivider()
                        AddressBlock(
                            index = i,
                            address = a,
                            count = input.addresses.size,
                            err = ::err,
                            onChange = { f -> input = input.copy(addresses = input.addresses.replaced(i, f)) },
                            onCep = { v ->
                                val masked = ContactsMasks.cep(v)
                                val changed = ContactsMasks.digits(masked) != ContactsMasks.digits(a.zipCode)
                                input = input.copy(addresses = input.addresses.replaced(i) { it.copy(zipCode = masked) })
                                if (changed && ContactsMasks.digits(masked).length == 8) fillAddress(i, masked)
                            },
                            onRemove = { input = input.copy(addresses = input.addresses.removedAt(i)) },
                        )
                    }
                    AddFieldButton("Adicionar endereço", "plus", Modifier.testTag("contacts.form.addAddress"), enabled = input.addresses.size < 10) {
                        input = input.copy(addresses = input.addresses + ContactAddress())
                    }
                }

                if (isPerson) {
                    OrvyaDivider()
                    Collapsible("Dados complementares", "person.crop.rectangle", showComplementary, { showComplementary = it }, Modifier.track(FormSection.COMPLEMENTARY)) {
                        ContactOptionalField("Nome do pai", input.fatherName, { input = input.copy(fatherName = it) }, capitalization = KeyboardCapitalization.Words)
                        ContactOptionalField("Nome da mãe", input.motherName, { input = input.copy(motherName = it) }, capitalization = KeyboardCapitalization.Words)
                        ContactOptionalField("Nacionalidade", input.nationality, { input = input.copy(nationality = it) }, placeholder = "Ex.: brasileira")
                        ContactOptionalField("Naturalidade (cidade)", input.birthplaceCity, { input = input.copy(birthplaceCity = it) }, capitalization = KeyboardCapitalization.Words)
                        ContactOptionalField("Naturalidade (país)", input.birthplaceCountry, { input = input.copy(birthplaceCountry = it) }, capitalization = KeyboardCapitalization.Words)
                        ContactOptionalField("Origem", input.origin, { input = input.copy(origin = it) }, placeholder = "Ex.: indicação, site")
                        ContactOptionalField("Empresa", input.company, { input = input.copy(company = it) })
                        ContactOptionalField("Profissão", input.profession, { input = input.copy(profession = it) })
                        ContactOptionalField("Atividade econômica", input.economicActivity, { input = input.copy(economicActivity = it) }, placeholder = "Código CNAE")
                        ContactOptionalField("Código", input.code, { input = input.copy(code = it) }, placeholder = "Código interno")
                        ContactToggle("Falecido", input.isDeceased) { input = input.copy(isDeceased = it) }
                        if (input.isDeceased) {
                            ContactDateField("Data do óbito", input.deathDate, { input = input.copy(deathDate = it) }, error = err("deathDate"))
                        }
                    }
                    OrvyaDivider()
                    Collapsible("Outros documentos", "doc.text", showOtherDocs, { showOtherDocs = it }, Modifier.track(FormSection.OTHER_DOCUMENTS)) {
                        OtherDocuments(input.documents) { f -> docs(f) }
                    }
                }
                OrvyaDivider()

                Collapsible("Conta bancária", "building.columns", showBank, { showBank = it }, Modifier.track(FormSection.BANK)) {
                    val bank = input.bankAccount
                    fun setBank(f: (net.orvya.feature.contacts.data.ContactBankAccount) -> net.orvya.feature.contacts.data.ContactBankAccount) {
                        input = input.copy(bankAccount = f(input.bankAccount))
                    }
                    ContactMenuPicker(
                        "Tipo de conta",
                        listOf(ChoiceOption<String?>(null, "Não informado"), ChoiceOption<String?>("CHECKING", "Conta corrente"), ChoiceOption<String?>("SAVINGS", "Conta poupança")),
                        bank.type, { v -> setBank { it.copy(type = v) } }, placeholder = "Não informado",
                    )
                    ContactOptionalField("Banco", bank.bank, { v -> setBank { it.copy(bank = v) } }, placeholder = "Código ou nome")
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        ContactOptionalField("Agência", bank.agency, { v -> setBank { it.copy(agency = v) } }, Modifier.weight(1f), keyboard = KeyboardType.Number)
                        ContactOptionalField("Conta", bank.account, { v -> setBank { it.copy(account = v) } }, Modifier.weight(1f), placeholder = "Com dígito", keyboard = KeyboardType.Number)
                    }
                    ContactOptionalField("Chave PIX", bank.pix, { v -> setBank { it.copy(pix = v) } }, capitalization = KeyboardCapitalization.None)
                }
                OrvyaDivider()

                Collapsible("Comentários", "text.bubble", showComments, { showComments = it }, Modifier.track(FormSection.COMMENTS)) {
                    FilledTextField(
                        "Comentários", input.comments ?: "", { input = input.copy(comments = it) },
                        Modifier.testTag("contacts.form.comments"), multiline = true, error = err("comments") != null,
                    )
                    err("comments")?.let { net.orvya.core.ui.FieldErrorText(it) }
                }

                // "Não usar IA" (quando o escritório tem a análise com IA configurada).
                if (session.me?.flag("aiAnalysisSetup") == true) {
                    OrvyaDivider()
                    FormBlock(Modifier.track(FormSection.AI), spacing = 16) {
                        ContactSectionHeader("Análise com IA", "sparkles")
                        ContactToggle("O cliente pediu para não usar IA nos dados dele", input.aiOptOut ?: false) { input = input.copy(aiOptOut = it) }
                        Text(
                            "Marcado, a análise com IA fica desligada nos processos, publicações, andamentos e documentos deste cliente.",
                            style = Orvya.type.footnote,
                            color = Orvya.colors.graphite,
                        )
                    }
                }
            }
        }
    }

    OrvyaDialog(
        visible = showDiscard,
        onDismiss = { showDiscard = false },
        title = "Descartar alterações?",
        buttons = listOf(
            DialogButton("Descartar", DialogRole.DESTRUCTIVE) {
                onDirtyChange(false)
                close()
            },
            DialogButton("Continuar editando", DialogRole.CANCEL),
        ),
    )
}

// MARK: - Blocos do formulário

@Composable
private fun FormBlock(modifier: Modifier = Modifier, spacing: Int = 20, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().padding(vertical = 24.dp), verticalArrangement = Arrangement.spacedBy(spacing.dp), content = content)
}

/** Um endereço: tipo, CEP, rua, número e complemento, bairro, cidade e UF, país e o remover. */
@Composable
private fun AddressBlock(
    index: Int,
    address: ContactAddress,
    count: Int,
    err: (String) -> String?,
    onChange: ((ContactAddress) -> ContactAddress) -> Unit,
    onCep: (String) -> Unit,
    onRemove: () -> Unit,
) {
    val i = index
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text(
            if (count > 1) "Endereço ${i + 1}" else "Endereço",
            style = Orvya.type.body.w(FontWeight.SemiBold),
            color = Orvya.colors.ink,
            modifier = Modifier.semantics { heading() },
        )
        ContactMenuPicker("Tipo", options(ContactLabels.emailTypes), address.type ?: "BUSINESS", { v -> onChange { it.copy(type = v) } })
        ContactPlainField(
            "CEP", address.zipCode, onCep, placeholder = "00000-000", required = true, error = err("addresses.$i.zipCode"),
            keyboard = KeyboardType.Number, testTag = "contacts.form.cep.$i",
        )
        ContactPlainField("Rua", address.street, { v -> onChange { it.copy(street = v) } }, required = true, error = err("addresses.$i.street"), testTag = "contacts.form.street.$i")
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            // Teclado de texto com números (ex.: "S/N", "120A").
            ContactPlainField(
                "Número", address.number, { v -> onChange { it.copy(number = v) } }, Modifier.weight(1f), required = true,
                error = err("addresses.$i.number"), testTag = "contacts.form.number.$i",
            )
            ContactPlainField("Complemento", address.complement ?: "", { v -> onChange { it.copy(complement = v.ifEmpty { null }) } }, Modifier.weight(1f))
        }
        ContactPlainField("Bairro", address.district, { v -> onChange { it.copy(district = v) } }, required = true, error = err("addresses.$i.district"), testTag = "contacts.form.district.$i")
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ContactPlainField("Cidade", address.city, { v -> onChange { it.copy(city = v) } }, Modifier.weight(1f), required = true, error = err("addresses.$i.city"), testTag = "contacts.form.city.$i")
            ContactMenuPicker(
                "Estado", listOf(ChoiceOption("", "UF")) + ContactLabels.ufs.map { ChoiceOption(it, it) }, address.state,
                { v -> onChange { it.copy(state = v) } }, Modifier.width(112.dp), placeholder = "UF", required = true, error = err("addresses.$i.state"),
                valueText = address.state.ifEmpty { null },
            )
        }
        ContactPlainField("País", address.country, { v -> onChange { it.copy(country = v) } }, required = true, error = err("addresses.$i.country"), testTag = "contacts.form.country.$i")
        Row(
            Modifier.heightIn(min = 44.dp).pressDim(onClick = onRemove),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(sfIcon(net.orvya.core.ui.OrvyaIcon.delete), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
            Text("Remover endereço", style = Orvya.type.body, color = Orvya.colors.statusDanger)
        }
    }
}

@Composable
private fun OtherDocuments(d: ContactDocuments, onChange: ((ContactDocuments) -> ContactDocuments) -> Unit) {
    val ctps = d.ctps ?: ContactDocuments.CTPS()
    val voter = d.voter ?: ContactDocuments.Voter()
    val cnh = d.cnh ?: ContactDocuments.CNH()
    val reservist = d.reservist ?: ContactDocuments.Reservist()
    val passport = d.passport ?: ContactDocuments.Passport()
    DocTitle("CTPS")
    ContactOptionalField("Número da CTPS", ctps.number, { v -> onChange { it.copy(ctps = ctps.copy(number = v)) } })
    ContactOptionalField("Série", ctps.series, { v -> onChange { it.copy(ctps = ctps.copy(series = v)) } })
    ContactDateField("Emissão da CTPS", ctps.issuedAt.asLocalDate(), { v -> onChange { it.copy(ctps = ctps.copy(issuedAt = v?.iso)) } })
    ContactMenuPicker(
        "UF da CTPS", listOf(ChoiceOption<String?>(null, "UF")) + ContactLabels.ufs.map { ChoiceOption<String?>(it, it) }, ctps.uf,
        { v -> onChange { it.copy(ctps = ctps.copy(uf = v)) } }, placeholder = "UF", valueText = ctps.uf,
    )
    DocTitle("Título de eleitor")
    ContactOptionalField("Número do título", voter.number, { v -> onChange { it.copy(voter = voter.copy(number = v)) } }, keyboard = KeyboardType.Number)
    ContactOptionalField("Zona", voter.zone, { v -> onChange { it.copy(voter = voter.copy(zone = v)) } }, keyboard = KeyboardType.Number)
    ContactOptionalField("Seção", voter.section, { v -> onChange { it.copy(voter = voter.copy(section = v)) } }, keyboard = KeyboardType.Number)
    ContactOptionalField("PIS", d.pis, { v -> onChange { it.copy(pis = v) } }, keyboard = KeyboardType.Number)
    DocTitle("CNH")
    ContactOptionalField("Número da CNH", cnh.number, { v -> onChange { it.copy(cnh = cnh.copy(number = v)) } }, keyboard = KeyboardType.Number)
    ContactOptionalField("Categoria", cnh.category, { v -> onChange { it.copy(cnh = cnh.copy(category = v)) } }, placeholder = "Ex.: AB", capitalization = KeyboardCapitalization.Characters)
    ContactDateField("Vencimento da CNH", cnh.expiresAt.asLocalDate(), { v -> onChange { it.copy(cnh = cnh.copy(expiresAt = v?.iso)) } })
    DocTitle("Certidão de reservista")
    ContactOptionalField("Número da certidão", reservist.number, { v -> onChange { it.copy(reservist = reservist.copy(number = v)) } })
    ContactOptionalField("Espécie", reservist.kind, { v -> onChange { it.copy(reservist = reservist.copy(kind = v)) } })
    ContactOptionalField("Categoria da certidão", reservist.category, { v -> onChange { it.copy(reservist = reservist.copy(category = v)) } })
    DocTitle("Passaporte")
    ContactOptionalField("Número do passaporte", passport.number, { v -> onChange { it.copy(passport = passport.copy(number = v)) } }, capitalization = KeyboardCapitalization.Characters)
    ContactOptionalField("Tipo", passport.type, { v -> onChange { it.copy(passport = passport.copy(type = v)) } })
    ContactOptionalField("País emissor", passport.issuer, { v -> onChange { it.copy(passport = passport.copy(issuer = v)) } })
    ContactOptionalField("Autoridade", passport.authority, { v -> onChange { it.copy(passport = passport.copy(authority = v)) } })
    ContactDateField("Vencimento do passaporte", passport.expiresAt.asLocalDate(), { v -> onChange { it.copy(passport = passport.copy(expiresAt = v?.iso)) } })
}

/** Subtítulo dos blocos de "Outros documentos". */
@Composable
private fun DocTitle(text: String) {
    Text(
        text,
        style = Orvya.type.body.w(FontWeight.SemiBold),
        color = Orvya.colors.ink,
        modifier = Modifier.padding(top = 4.dp).semantics { heading() },
    )
}

@Composable
private fun OptionalPicker(title: String, selection: String?, table: List<Pair<String, String>>, onSelect: (String?) -> Unit) {
    ContactMenuPicker(
        title,
        listOf(ChoiceOption<String?>(null, "Selecione")) + table.map { ChoiceOption<String?>(it.first, it.second) },
        selection, onSelect,
        valueText = ContactLabels.label(table, selection),
    )
}

// MARK: - Componentes do formulário

/**
 * Cabeçalho de seção no padrão do Astrea: ícone azul, título em seminegrito e, à direita, o chevron das recolhíveis (o
 * adicionar das seções com itens é o campo cinza do fim da seção).
 */
@Composable
private fun ContactSectionHeader(title: String, icon: String, modifier: Modifier = Modifier, trailing: (@Composable RowScope.() -> Unit)? = null) {
    Row(modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.width(28.dp).size(24.dp))
        Spacer(Modifier.width(14.dp))
        Text(
            title,
            style = Orvya.type.title3.w(FontWeight.SemiBold),
            color = Orvya.colors.ink,
            modifier = Modifier.weight(1f).semantics { heading() },
        )
        trailing?.invoke(this)
    }
}

/** Seção recolhível do Astrea: o cabeçalho com o chevron azul abre e fecha o conteúdo. */
@Composable
private fun Collapsible(
    title: String,
    icon: String,
    expanded: Boolean,
    onToggle: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    val angle by animateFloatAsState(if (expanded) 90f else 0f, label = "chevron")
    FormBlock(modifier) {
        ContactSectionHeader(
            title, icon,
            Modifier.pressDim { onToggle(!expanded) }.semantics { stateDescription = if (expanded) "Expandida" else "Recolhida" },
        ) {
            // Seta para a direita que gira para baixo ao abrir, como o disclosure do iOS.
            Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) {
                Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp).rotate(angle))
            }
        }
        if (expanded) content()
    }
}

/** Seletor rotulado no padrão do Astrea: o valor no campo preenchido abre o menu com as opções. */
@Composable
private fun <T> ContactMenuPicker(
    title: String,
    options: List<ChoiceOption<T>>,
    selection: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "Selecione",
    required: Boolean = false,
    error: String? = null,
    testTag: String? = null,
    valueText: String? = options.firstOrNull { it.value == selection }?.title,
) {
    var open by remember { mutableStateOf(false) }
    FieldBlock(title, modifier, required = required, error = error) {
        Box(Modifier.fillMaxWidth()) {
            FilledValueLabel(
                valueText, placeholder,
                Modifier.testTag(testTag ?: title)
                    .then(if (error != null) Modifier.border(1.dp, Orvya.colors.statusDanger, RoundedCornerShape(OrvyaRadius.control)) else Modifier),
            ) { open = true }
            OrvyaDropdown(open, { open = false }, options.map { o -> MenuItem(o.title, checked = o.value == selection) { onSelect(o.value) } })
        }
    }
}

/** Campo de texto rotulado e preenchido: o rótulo em cima, o fundo cinza névoa e o erro do campo embaixo. */
@Composable
private fun ContactPlainField(
    title: String,
    value: String,
    onChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String? = null,
    required: Boolean = false,
    error: String? = null,
    keyboard: KeyboardType = KeyboardType.Text,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    testTag: String? = null,
) {
    FieldBlock(title, modifier, required = required, error = error) {
        FilledTextField(
            placeholder ?: title, value, onChange,
            Modifier.testTag(testTag ?: title),
            error = error != null,
            keyboardType = keyboard,
            capitalization = capitalization,
        )
    }
}

/** Campo de texto opcional (`String?`): vazio vira `null`, com a máscara de dígitos quando houver. */
@Composable
private fun ContactOptionalField(
    title: String,
    value: String?,
    onChange: (String?) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String? = null,
    error: String? = null,
    mask: ((String) -> String)? = null,
    keyboard: KeyboardType = KeyboardType.Text,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    testTag: String? = null,
) {
    ContactPlainField(
        title, value ?: "",
        { v ->
            val masked = mask?.invoke(v) ?: v
            onChange(masked.ifEmpty { null })
        },
        modifier, placeholder, error = error, keyboard = keyboard, capitalization = capitalization, testTag = testTag,
    )
}

/**
 * Data civil opcional no campo preenchido: "Adicionar" quando vazia (abre o calendário do sistema); a data e o limpar
 * quando preenchida.
 */
@Composable
private fun ContactDateField(title: String, date: LocalDate?, onChange: (LocalDate?) -> Unit, error: String? = null) {
    var open by remember { mutableStateOf(false) }
    val errorBorder = if (error != null) Modifier.border(1.dp, Orvya.colors.statusDanger, RoundedCornerShape(OrvyaRadius.control)) else Modifier
    FieldBlock(title, error = error) {
        if (date != null) {
            Row(Modifier.fillMaxWidth().then(errorBorder).fieldBackground(), verticalAlignment = Alignment.CenterVertically) {
                Icon(sfIcon("calendar"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(12.dp))
                Text(
                    BR.date(date),
                    style = Orvya.type.body,
                    color = Orvya.colors.ink,
                    modifier = Modifier.weight(1f).heightIn(min = 52.dp).pressDim { open = true }.padding(vertical = 15.dp),
                )
                ActionIconButton("xmark.circle.fill", "Limpar ${title.lowercase()}", tint = Orvya.colors.icon) { onChange(null) }
            }
        } else {
            FilledValueLabel(null, "Adicionar", errorBorder, icon = "calendar", showsDisclosure = false) { open = true }
        }
    }
    if (open) {
        DatePickerDialogView(date ?: LocalDate.now(SaoPaulo), onDismiss = { open = false }) {
            onChange(it)
            open = false
        }
    }
}

/** Interruptor com o rótulo à esquerda, sem a margem das linhas de formulário. */
@Composable
private fun ContactToggle(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).pressDim { onChange(!checked) },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        Spacer(Modifier.width(12.dp))
        OrvyaSwitch(checked, onChange)
    }
}

/** Remover (−) em vermelho ao lado de um item. */
@Composable
private fun RemoveButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    ActionIconButton("minus.circle.fill", label, modifier, tint = Orvya.colors.statusDanger, onClick = onClick)
}
