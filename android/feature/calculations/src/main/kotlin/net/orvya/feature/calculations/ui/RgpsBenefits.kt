package net.orvya.feature.calculations.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.CalcDates
import net.orvya.feature.calculations.data.RgpsDetail
import net.orvya.feature.calculations.data.RgpsLabels
import net.orvya.feature.calculations.data.RgpsOption
import net.orvya.feature.calculations.data.RgpsReadingType
import net.orvya.feature.calculations.data.RgpsSalaries
import net.orvya.feature.calculations.data.RgpsTime
import net.orvya.kit.BR
import net.orvya.kit.boolValue
import net.orvya.kit.doubleValue
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.iso
import net.orvya.kit.stringValue

internal fun js(s: String): JsonElement = JsonPrimitive(s)
internal fun jo(vararg pairs: Pair<String, JsonElement>): JsonObject = JsonObject(mapOf(*pairs))
internal val JsonElement?.list: List<JsonElement> get() = (this as? JsonArray) ?: emptyList()

private object RgpsBenefits {
    val inputKeys = listOf(
        "dataApuracao", "der", "fatoGerador", "dataAcidente", "dadosSegurado", "opcoesContagem", "periodosContribuicao", "periodosPcd",
        "salarios", "salariosAnoCivil", "processo", "marcoTemporal", "aplicarIrsmFev94", "calcularRmiPcdComRegraAnterior",
        "criterioSalarioMaternidade", "descarteManual", "beneficios",
    )

    fun defaults(): Map<String, JsonElement> = mapOf(
        "dataApuracao" to js(CalcDates.todaySP().iso),
        "der" to JsonNull,
        "dadosSegurado" to jo("nascimento" to js(""), "sexo" to js(""), "tipo" to js("COMUM")),
        "opcoesContagem" to jo("especie" to JsonPrimitive(42)),
        "periodosContribuicao" to JsonArray(emptyList()),
        "periodosPcd" to JsonArray(emptyList()),
        "processo" to JsonObject(emptyMap()),
    )

    fun newPeriod(): Map<String, JsonElement> = mapOf(
        "dataInicial" to js(""), "dataFinal" to js(""), "descricao" to js(""), "formaContagem" to js("COMUM"), "naturezaVinculo" to js("EMPREGADO"),
        "motivoContagem" to js("NAO_DEFINIDO"), "contarCarencia" to JsonPrimitive(true), "prioritario" to JsonPrimitive(false), "salarios" to JsonArray(emptyList()),
    )
}

/** RGPS Benefícios: tempo de contribuição, análise de benefícios (regras da EC 103/2019) e RMI, pela Fábrica de Cálculos. */
@Composable
internal fun RgpsBenefitsView(id: String?, prefillMatterId: String? = null, prefillContactId: String? = null) {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val model = rememberRgpsModel("BENEFICIOS", id) { RgpsBenefits.defaults() }
    val previewer = rememberFilePreviewer()
    var pendingCnis by remember { mutableStateOf<JsonElement?>(null) }
    // Períodos de deficiência abertos (o recém-incluído abre já com os campos).
    var expandedPcd by remember { mutableStateOf(setOf<Int>()) }
    val readOnly = session.me?.isReadOnly == true
    val editable = model.editable(readOnly) && !model.isRunning
    val especie = model.int("opcoesContagem.especie")
    val tipo = model.value("dadosSegurado.tipo").stringValue ?: "COMUM"

    LaunchedEffect(model) { model.start(session.client, prefillMatterId, prefillContactId) }

    fun applyCnis(r: JsonElement) {
        val periods = r["periodosContribuicao"].list.map { p -> JsonObject(RgpsBenefits.newPeriod() + ((p as? JsonObject) ?: emptyMap())) }
        model.setArray("periodosContribuicao", periods)
        model.setArray("salariosAnoCivil", r["salariosAnoCivil"].list)
        r["dadosSegurado"]["nascimento"].stringValue?.takeIf { it.isNotEmpty() }?.let { model.set("dadosSegurado.nascimento", js(it)) }
        val name = r["dadosSegurado"]["nome"].stringValue
        if (model.description.isEmpty() && !name.isNullOrEmpty()) model.description = "RGPS Benefícios — $name"
    }

    RgpsEditorScaffold(
        model, "RGPS Benefícios", previewer,
        onDuplicated = { newId -> navigator.push { RgpsBenefitsView(newId) } },
        testTag = "calculations.rgps.beneficios.tela",
    ) {
        when {
            session.me?.flag("rgpsCalculations") != true -> CalcPlanUnavailable("Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
            model.id != null && model.detail == null -> {
                val e = model.loadError
                if (e != null) ErrorStateView(e) { model.load() } else LoadingStateView()
            }
            else -> RefreshBox(onRefresh = { if (!model.dirty) model.load() }) {
                OrvyaForm(Modifier.testTag("calculations.rgps.beneficios")) {
                    RgpsNoticesSection(model)
                    RgpsLinksSection(model, RgpsReadingType.CALC_TEMPO, RgpsBenefits.inputKeys, editable)

                    // Segurado e datas
                    FormSection("Segurado e datas", modifier = Modifier.calcDisabled(!editable)) {
                        CalcDateField("Data de nascimento", model.date("dadosSegurado.nascimento"), { model.setRequiredDate("dadosSegurado.nascimento", it) }, allowsClear = false, testTag = "calculations.rgps.nascimento")
                        FormPicker(
                            "Sexo", listOf(ChoiceOption("", "Escolha"), ChoiceOption("F", "Feminino"), ChoiceOption("M", "Masculino")),
                            model.choice("dadosSegurado.sexo", ""), { model.setChoice("dadosSegurado.sexo", it) }, Modifier.testTag("calculations.rgps.sexo"),
                        )
                        CalcOptionPicker("Tipo de segurado", RgpsLabels.tipoSegurado, model.choice("dadosSegurado.tipo", "COMUM"), { model.setChoice("dadosSegurado.tipo", it) })
                        CalcDateField("Data de apuração", model.date("dataApuracao"), { model.setRequiredDate("dataApuracao", it) }, allowsClear = false)
                        CalcDateField("DER", model.date("der"), { model.setDate("der", it) })
                        CalcDateField("Fato gerador", model.date("fatoGerador"), { model.setDate("fatoGerador", it) })
                        if (especie == 93) CalcDateField("Data do acidente", model.date("dataAcidente"), { model.setDate("dataAcidente", it) })
                    }

                    // Benefício e opções de contagem
                    FormSection("Benefício e opções de contagem", modifier = Modifier.calcDisabled(!editable)) {
                        FormPicker(
                            "Espécie", listOf(ChoiceOption(0, "Escolha")) + RgpsLabels.especies.map { ChoiceOption(it.first, "${it.first} — ${it.second}") },
                            especie ?: 0, { model.set("opcoesContagem.especie", if (it == 0) JsonNull else JsonPrimitive(it)) }, Modifier.testTag("calculations.rgps.especie"),
                        )
                        CalcOptionalPicker("Marco da carência", RgpsLabels.marcoCarencia, model.optionalText("opcoesContagem.marcoCarencia"), { model.setOptionalText("opcoesContagem.marcoCarencia", it) })
                        if (tipo == "PCD" && especie == 41) {
                            CalcOptionalPicker("Requisito da aposentadoria por idade PcD", RgpsLabels.requisitoB41Pcd, model.optionalText("opcoesContagem.requisitoB41Pcd"), { model.setOptionalText("opcoesContagem.requisitoB41Pcd", it) })
                        }
                        if ((especie ?: 0) in listOf(21, 25, 93)) {
                            CalcIntegerField("Número de dependentes", model.int("opcoesContagem.numeroDependentes"), { model.setInt("opcoesContagem.numeroDependentes", it) })
                        }
                        if ((especie ?: 0) in listOf(36, 94)) {
                            FormPicker(
                                "Percentual do auxílio-acidente",
                                listOf(ChoiceOption("", "Padrão da Fábrica"), ChoiceOption("0.3", "30%"), ChoiceOption("0.4", "40%"), ChoiceOption("0.6", "60%")),
                                model.value("opcoesContagem.coeficienteAuxilioAcidente").doubleValue?.toString() ?: "",
                                { model.set("opcoesContagem.coeficienteAuxilioAcidente", it.toDoubleOrNull()?.let { d -> JsonPrimitive(d) }) },
                            )
                        }
                        FormToggle("Analisar todos os grupos de benefícios", model.options.porGrupos == true, { model.options = model.options.copy(porGrupos = it) })
                        FormToggle("Calcular também a RMI", model.options.calcularRmi == true, { model.options = model.options.copy(calcularRmi = it) })
                        FormToggle("Carência após a EC 103 nos programados", model.bool("opcoesContagem.carenciaAposEc103"), { model.setBool("opcoesContagem.carenciaAposEc103", it) })
                        FormToggle("Fator previdenciário após a EC 103", model.bool("opcoesContagem.aplicarFatorAposEc103"), { model.setBool("opcoesContagem.aplicarFatorAposEc103", it) })
                        FormToggle("Incorporar a prorrogação de 120 contribuições", model.bool("opcoesContagem.incorporar120Contribuicoes"), { model.setBool("opcoesContagem.incorporar120Contribuicoes", it) })
                        if ((especie ?: 0) in listOf(31, 32)) FormToggle("Isenção de carência (B31/B32)", model.bool("opcoesContagem.isencaoCarenciaB31ouB32"), { model.setBool("opcoesContagem.isencaoCarenciaB31ouB32", it) })
                        if (especie == 41 && tipo == "RURICOLA") FormToggle("Contagem multiplicada da carência rural (Lei 11.718/2008)", model.bool("opcoesContagem.aplicarArt3Lei11718"), { model.setBool("opcoesContagem.aplicarArt3Lei11718", it) })
                        if (especie == 46) FormToggle("Dispensar a idade do art. 19, § 1º, I, da EC 103", model.bool("opcoesContagem.exigirIdadeMinimaB46Ec103"), { model.setBool("opcoesContagem.exigirIdadeMinimaB46Ec103", it) })
                        CalcDisclosure("Análise de recolhimentos") {
                            Exclusion(model, "analisarCompetenciasAbaixoDoMinimoAposEc103", "inicioExclusaoAbaixoMinimoEc103", "efeitosExclusaoAbaixoMinimoEc103", "Excluir competências abaixo do mínimo após a EC 103", RgpsLabels.efeitosExclusaoEc103)
                            Exclusion(model, "analisarRecolhimentosAbaixoDoMinimo", "inicioAnaliseRecolhimentosAbaixoDoMinimo", "efeitosExclusaoRecolhimentosAbaixoDoMinimo", "Excluir recolhimentos de CI/facultativo abaixo do mínimo", RgpsLabels.efeitosExclusao)
                            Exclusion(model, "analisarRecolhimentosEmAtraso", "inicioAnaliseRecolhimentosEmAtraso", "efeitosExclusaoRecolhimentosEmAtraso", "Excluir recolhimentos em atraso", RgpsLabels.efeitosExclusao)
                            Exclusion(model, "excluirRecolhidoAposFatoGerador", "inicioExclusaoRecolhidoAposFatoGerador", "efeitosExclusaoRecolhidoAposFatoGerador", "Excluir recolhimentos feitos após o fato gerador", RgpsLabels.efeitosExclusao)
                        }
                        if (model.options.calcularRmi == true) {
                            CalcOptionalPicker("Marco temporal da RMI", RgpsLabels.marcosTemporais, model.optionalText("marcoTemporal"), { model.setOptionalText("marcoTemporal", it) }, noneLabel = "Todos os marcos")
                            CalcOptionalPicker("Salário-maternidade", RgpsLabels.criterioSalarioMaternidade, model.optionalText("criterioSalarioMaternidade"), { model.setOptionalText("criterioSalarioMaternidade", it) })
                            FormToggle("Aplicar o IRSM de fevereiro de 1994", model.bool("aplicarIrsmFev94"), { model.setBool("aplicarIrsmFev94", it) })
                            if (tipo == "PCD") FormToggle("PcD também pela regra anterior (Lei 9.876/1999)", model.bool("calcularRmiPcdComRegraAnterior"), { model.setBool("calcularRmiPcdComRegraAnterior", it) })
                        }
                    }

                    // Períodos de contribuição
                    val periods = model.array("periodosContribuicao")
                    val salaries = model.array("salariosAnoCivil").size
                    FormSection(
                        "Períodos de contribuição",
                        footer = if (periods.isEmpty()) null else "${periods.size} ${if (periods.size == 1) "período" else "períodos"}${if (salaries > 0) " · $salaries salários consolidados por ano civil" else ""}",
                    ) {
                        RgpsReadingButton(RgpsReadingType.CNIS, "Importar CNIS", arrayOf("application/pdf", "text/plain"), disabled = !editable || model.integration?.active != true) { r ->
                            if (periods.isEmpty()) applyCnis(r) else pendingCnis = r
                        }
                        periods.forEachIndexed { i, p ->
                            ListRow(
                                onClick = { navigator.push { RgpsPeriodEditor(model, i, editable) } },
                                actions = if (editable) listOf(MenuItem("Remover", icon = "trash", destructive = true) {
                                    model.setArray("periodosContribuicao", model.array("periodosContribuicao").filterIndexed { j, _ -> j != i })
                                }) else emptyList(),
                            ) {
                                PeriodRow(p, i, Modifier.weight(1f))
                                Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
                            }
                            RowDivider()
                        }
                        if (editable) {
                            AddFieldButton("Incluir período", modifier = Modifier.testTag("calculations.rgps.periodo.incluir")) {
                                model.setArray("periodosContribuicao", periods + JsonObject(RgpsBenefits.newPeriod()))
                            }
                        }
                    }

                    // Períodos de deficiência
                    if (tipo == "PCD") {
                        val rows = model.array("periodosPcd")
                        FormSection("Períodos de deficiência", footer = "Grau da deficiência em cada período (LC 142/2013).", modifier = Modifier.calcDisabled(!editable)) {
                            rows.forEachIndexed { i, row ->
                                CalcDisclosure(
                                    "Período ${i + 1}", expanded = i in expandedPcd,
                                    onExpandedChange = { open -> expandedPcd = if (open) expandedPcd + i else expandedPcd - i },
                                    subtitle = pcdSummary(row),
                                    actions = if (editable) listOf(MenuItem("Remover", icon = "trash", destructive = true) {
                                        model.setArray("periodosPcd", model.array("periodosPcd").filterIndexed { j, _ -> j != i })
                                        expandedPcd = emptySet()
                                    }) else emptyList(),
                                ) {
                                    CalcDateField("Início", model.date("periodosPcd.$i.dataInicial"), { model.setRequiredDate("periodosPcd.$i.dataInicial", it) }, allowsClear = false)
                                    CalcDateField("Término", model.date("periodosPcd.$i.dataFinal"), { model.setRequiredDate("periodosPcd.$i.dataFinal", it) }, allowsClear = false)
                                    CalcOptionPicker("Grau", RgpsLabels.grauDeficiencia, model.choice("periodosPcd.$i.grauDeficiencia", "LEVE"), { model.setChoice("periodosPcd.$i.grauDeficiencia", it) })
                                }
                            }
                            if (editable) {
                                AddFieldButton("Incluir período de deficiência") {
                                    expandedPcd = expandedPcd + rows.size
                                    model.setArray("periodosPcd", rows + jo("dataInicial" to js(""), "dataFinal" to js(""), "grauDeficiencia" to js("LEVE")))
                                }
                            }
                        }
                    }

                    // Identificação no demonstrativo
                    FormSection("Identificação no demonstrativo", footer = "Aparece só no PDF da Fábrica. Envie apenas o necessário.", modifier = Modifier.calcDisabled(!editable)) {
                        FormTextField("Nome do cálculo", model.text("processo.nomeCalculo"), { model.setText("processo.nomeCalculo", it, 200) })
                        FormTextField("Número do processo", model.text("processo.numero"), { model.setText("processo.numero", it, 30) })
                        FormTextField("Parte autora", model.text("processo.autor"), { model.setText("processo.autor", it, 200) })
                    }

                    RgpsBenefitsResultSections(model.detail)
                    RgpsOutputsSection(model, previewer)
                }
            }
        }
    }

    OrvyaDialog(
        pendingCnis != null, { pendingCnis = null }, "Substituir os períodos?",
        "Os períodos e salários do extrato CNIS vão substituir os períodos atuais do cálculo.",
        listOf(
            DialogButton("Substituir") {
                pendingCnis?.let { applyCnis(it) }
                pendingCnis = null
            },
            DialogButton("Cancelar", DialogRole.CANCEL) { pendingCnis = null },
        ),
    )
}

@Composable
private fun Exclusion(model: RgpsEditorModel, flag: String, start: String, effects: String, label: String, options: List<RgpsOption>) {
    FormToggle(label, model.bool("opcoesContagem.$flag"), { model.setBool("opcoesContagem.$flag", it) })
    if (model.value("opcoesContagem.$flag").boolValue == true) {
        FormTextField(
            "A partir da competência (AAAA-MM)", model.value("opcoesContagem.$start").stringValue ?: "",
            { model.set("opcoesContagem.$start", if (it.isEmpty()) JsonNull else js(it.take(7))) },
            keyboardType = androidx.compose.ui.text.input.KeyboardType.Text,
        )
        CalcOptionalPicker("Efeitos", options, model.optionalText("opcoesContagem.$effects"), { model.setOptionalText("opcoesContagem.$effects", it) })
    }
}

@Composable
private fun PeriodRow(p: JsonElement, index: Int, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(
            "${index + 1}. ${p["descricao"].stringValue?.ifEmpty { null } ?: "Período"}",
            style = Orvya.type.body,
            color = if (p["excluido"].boolValue == true) Orvya.colors.graphite else Orvya.colors.ink,
        )
        val salaries = p["salarios"].list.size
        Text(
            listOfNotNull(
                "${CalcMoney.date(p["dataInicial"].stringValue)} a ${CalcMoney.date(p["dataFinal"].stringValue)}",
                RgpsLabels.label(RgpsLabels.formaContagem, p["formaContagem"].stringValue),
                if (salaries == 1) "1 salário" else if (salaries > 1) "$salaries salários" else null,
            ).joinToString(" · "),
            style = Orvya.type.caption, color = Orvya.colors.graphite,
        )
    }
}

/** "01/01/2010 a 31/12/2015 · Moderada", no título do período de deficiência. */
private fun pcdSummary(p: JsonElement): String {
    val grade = RgpsLabels.label(RgpsLabels.grauDeficiencia, p["grauDeficiencia"].stringValue) ?: "Leve"
    return "${CalcMoney.date(p["dataInicial"].stringValue)} a ${CalcMoney.date(p["dataFinal"].stringValue)} · $grade"
}

/** Edição de um período de contribuição: datas, descrição, contagem, vínculo, carência, prioridade, motivo e salários. */
@Composable
private fun RgpsPeriodEditor(model: RgpsEditorModel, index: Int, editable: Boolean) {
    fun p(key: String) = "periodosContribuicao.$index.$key"
    var editingSalaries by remember { mutableStateOf(false) }
    var salariesText by remember { mutableStateOf("") }
    var salaryErrors by remember { mutableStateOf(listOf<String>()) }
    OrvyaScreen(title = "Período ${index + 1}") {
        OrvyaForm(Modifier.calcDisabled(!editable)) {
            FormSection {
                CalcDateField("Início", model.date(p("dataInicial")), { model.setRequiredDate(p("dataInicial"), it) }, allowsClear = false, testTag = "calculations.rgps.periodo.inicio")
                CalcDateField("Término", model.date(p("dataFinal")), { model.setRequiredDate(p("dataFinal"), it) }, allowsClear = false, testTag = "calculations.rgps.periodo.fim")
                FormTextField("Descrição", model.text(p("descricao")), { model.setText(p("descricao"), it) })
                CalcOptionPicker("Contagem", RgpsLabels.formaContagem, model.choice(p("formaContagem"), "COMUM"), { model.setChoice(p("formaContagem"), it) })
                CalcOptionalPicker("Vínculo", RgpsLabels.naturezaVinculo, model.optionalText(p("naturezaVinculo")), { model.setOptionalText(p("naturezaVinculo"), it) }, noneLabel = "—")
                FormToggle("Contar carência", model.bool(p("contarCarencia")), { model.setBool(p("contarCarencia"), it) })
                FormToggle("Prioritário", model.bool(p("prioritario")), { model.setBool(p("prioritario"), it) })
            }
            FormSection("Motivo da contagem e observações") {
                CalcOptionPicker("Motivo da contagem", RgpsLabels.motivoContagem, model.choice(p("motivoContagem"), "NAO_DEFINIDO"), { model.setChoice(p("motivoContagem"), it) })
                CalcDateField("Computável desde", model.date(p("computavelDesde")), { model.setDate(p("computavelDesde"), it) })
                FormMultilineField("Observação", model.text(p("observacao")), { model.setText(p("observacao"), it) }, minLines = 1)
            }
            FormSection {
                val n = model.array(p("salarios")).size
                FormNavRow("Salários de contribuição", Modifier.testTag("calculations.rgps.periodo.salarios"), value = if (n == 0) "Incluir" else if (n == 1) "1 salário" else "$n salários") {
                    salariesText = RgpsSalaries.text(model.array(p("salarios")))
                    salaryErrors = emptyList()
                    editingSalaries = true
                }
            }
        }
    }
    OrvyaSheet(visible = editingSalaries, onDismiss = { editingSalaries = false }) {
        PreventSheetDismiss(locked = salariesText != RgpsSalaries.text(model.array(p("salarios"))))
        OrvyaScreen(
            title = "Salários do período",
            bottomBar = {
                BottomAction("Aplicar salários", testTag = "calculations.rgps.salarios.aplicar") {
                    val (parsed, errors) = RgpsSalaries.parse(salariesText)
                    if (errors.isNotEmpty()) {
                        salaryErrors = errors
                    } else {
                        model.setArray(p("salarios"), parsed)
                        editingSalaries = false
                    }
                }
            },
        ) {
            OrvyaForm {
                FormSection("Uma competência por linha", footer = "Ex.: 01/2020 2.500,00. Cole a coluna de remunerações do CNIS ou de uma planilha.") {
                    FormMultilineField("01/2020 2.500,00", salariesText, { salariesText = it }, minLines = 8)
                }
                if (salaryErrors.isNotEmpty()) {
                    FormSection { salaryErrors.take(8).forEach { CalcNote(it, Orvya.colors.statusDanger, Orvya.type.body) } }
                }
            }
        }
    }
}

// MARK: - Resultado

/** Resultado da Fábrica: tempo de contribuição e benefícios (um bloco ou por grupo) e RMI. */
@Composable
private fun RgpsBenefitsResultSections(detail: RgpsDetail?) {
    val d = detail ?: return
    val r = d.result ?: return
    if (d.status != "COMPUTED") return
    val groups = r["tempo"] as? JsonArray
    if (r["porGrupos"].boolValue == true && groups != null) {
        FormSection("Resultado por grupo de benefícios") {
            groups.forEach { g ->
                val tipo = g["tipo"].stringValue
                val cumpridos = g["resultado"]["beneficios"]["cumpridos"].list.size
                val who = when (tipo) {
                    "PCD" -> "com deficiência"
                    "RURICOLA" -> "rurícola"
                    else -> "comum"
                }
                CalcDisclosure("${RgpsLabels.especieLabel(g["especie"].intValue)} · segurado $who · $cumpridos com requisitos cumpridos") {
                    RgpsTempoView(g["resultado"])
                }
            }
        }
    } else {
        val tempo = r["tempo"]
        if (tempo is JsonObject) FormSection("Resultado: tempo de contribuição e benefícios") { RgpsTempoView(tempo) }
    }
    r["rmiErro"].stringValue?.takeIf { it.isNotEmpty() }?.let { EditorBanner("A RMI não foi calculada. $it", StatusTone.WARNING) }
    val blocks = r["rmi"].list
    if (blocks.isNotEmpty()) {
        FormSection("Resultado: renda mensal inicial") { blocks.forEach { RgpsRmiBlock(it) } }
    }
}

private val requisitos = listOf("carencia", "idade", "tempo", "pontos", "pedagio", "tempoDeficiencia", "deficiencia", "qualidadeSegurado", "imediatidade")

private fun durationText(v: Int?): String = v?.let { "${RgpsTime.formatDuration(it, full = true)} (${BR.integer(it)} dias)" } ?: "—"

@Composable
private fun ColumnScope.RgpsTempoView(tempo: JsonElement?) {
    val t = tempo["totais"]
    if (t != null && t !is JsonNull) {
        LabeledRow("Tempo simples", durationText(t["simples"].intValue))
        LabeledRow("Tempo convertido", durationText(t["convertido"].intValue))
        LabeledRow("Carência", t["carencia"].intValue?.let { "$it ${if (it == 1) "contribuição" else "contribuições"}${t["carenciaRural"].intValue?.let { r -> " · rural: $r" } ?: ""}" } ?: "—")
        LabeledRow("Idade na apuração", t["idade"].doubleValue?.let { "${it.toInt()} anos" } ?: "—")
    }
    BenefitList("Benefícios com requisitos cumpridos", tempo["beneficios"]["cumpridos"].list, StatusTone.SUCCESS)
    BenefitList("Possível reafirmação da DER (Tema 995/STJ)", tempo["beneficios"]["possivelReafirmacao"].list, StatusTone.WARNING)
    val nao = tempo["beneficios"]["naoCumpridos"].list
    if (nao.isNotEmpty()) CalcDisclosure("Benefícios sem requisitos cumpridos (${nao.size})") { BenefitList(null, nao, StatusTone.NEUTRAL) }
    val periods = tempo["dadosPeriodos"].list
    if (periods.isNotEmpty()) {
        CalcDisclosure("Períodos analisados (${periods.size})") {
            periods.forEach { p ->
                Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        "${CalcMoney.date(p["dataInicial"].stringValue)} a ${CalcMoney.date(p["dataFinal"].stringValue)} · ${p["descricao"].stringValue ?: ""}",
                        style = Orvya.type.subheadline, color = if (p["excluido"].boolValue == true) Orvya.colors.graphite else Orvya.colors.ink,
                    )
                    Text(
                        listOfNotNull(
                            RgpsLabels.label(RgpsLabels.formaContagem, p["formaContagem"].stringValue),
                            p["fatorConversao"].doubleValue?.let { "fator ${CalcMoney.number(it)}" },
                            p["tempoSimples"].intValue?.let { "simples ${RgpsTime.formatDuration(it, full = true)}" },
                            p["tempoConvertido"].intValue?.let { "convertido ${RgpsTime.formatDuration(it, full = true)}" },
                            p["carencia"].intValue?.let { "carência $it" },
                        ).joinToString(" · "),
                        style = Orvya.type.caption, color = Orvya.colors.graphite,
                    )
                    p["notas"].list.mapNotNull { it.stringValue }.forEach { Text(it, style = Orvya.type.caption2, color = Orvya.colors.graphite) }
                }
            }
        }
    }
    val lines = t["demonstrativo"].list
    if (lines.any { it.stringValue != null }) {
        CalcDisclosure("Demonstrativo dos totais") {
            lines.forEach { l ->
                CalcNote(l.stringValue ?: "${l["rotulo"].stringValue ?: ""}: ${l["simples"].intValue?.let { RgpsTime.formatDuration(it, full = true) } ?: "—"}", Orvya.colors.ink)
            }
        }
    }
}

@Composable
private fun BenefitList(title: String?, items: List<JsonElement>, tone: StatusTone) {
    if (items.isEmpty()) return
    if (title != null) CalcNote(title, Orvya.colors.ink, Orvya.type.subheadline.w(FontWeight.SemiBold))
    items.forEach { b ->
        val ap = b["dadosApuracao"]["naApuracao"]
        Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            StatusBadge(RgpsLabels.especieLabel(b["especie"].intValue), tone)
            b["descricao"].stringValue?.let { Text(it, style = Orvya.type.subheadline, color = Orvya.colors.ink) }
            b["fundamento"].stringValue?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
            requisitos.forEach { key ->
                val req = ap[key]
                val res = req["resultado"]
                if (req != null && res != null && res !is JsonNull) {
                    val ok = res["cumprido"].boolValue == true
                    Row(verticalAlignment = Alignment.Top) {
                        Icon(sfIcon(if (ok) "checkmark" else "xmark"), contentDescription = if (ok) "Cumprido" else "Não cumprido", tint = if (ok) Orvya.colors.statusSuccess else Orvya.colors.graphite, modifier = Modifier.size(14.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(
                            "${req["rotulo"].stringValue ?: key}: ${res["porExtenso"].stringValue ?: ""}${res["nota"].stringValue?.let { " ($it)" } ?: ""}",
                            style = Orvya.type.caption, color = Orvya.colors.ink,
                        )
                    }
                }
            }
            ap["coeficiente"]["valor"].doubleValue?.let { coef ->
                val fp = ap["fatorPrevidenciario"]
                val fator = fp["valor"].doubleValue?.let { " · Fator previdenciário: ${CalcMoney.number(it, 4)}${if (fp["aplicar"].boolValue == true) "" else " (não aplicado)"}" } ?: ""
                Text("Coeficiente: ${CalcMoney.number(coef * (if (coef <= 1) 100.0 else 1.0))}%$fator", style = Orvya.type.caption, color = Orvya.colors.graphite)
            }
            b["alerta"].stringValue?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.statusWarning) }
        }
    }
}

@Composable
private fun RgpsRmiBlock(block: JsonElement) {
    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(RgpsLabels.label(RgpsLabels.marcosTemporais, block["marcoTemporal"].stringValue) ?: "Marco temporal", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
        block["maiorRmi"].doubleValue?.let { Text("Maior RMI: ${CalcMoney.brl(it)}", style = Orvya.type.subheadline, color = Orvya.colors.ink) }
        if (block["conclusao"]["completo"].boolValue == false) StatusBadge("Descartes interrompidos pelo limite", StatusTone.WARNING)
        block["aviso"].stringValue?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
        block["beneficiosMaisVantajosos"].list.forEach { x ->
            val rmi = x["dadosRmi"]
            Column(Modifier.padding(start = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(RgpsLabels.especieLabel(x["especie"].intValue), style = Orvya.type.subheadline, color = Orvya.colors.ink)
                x["fundamento"].stringValue?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
                SmallLabeled("PBC", "${CalcMoney.ym(rmi["competenciaInicial"].stringValue)} a ${CalcMoney.ym(rmi["competenciaFinal"].stringValue)}")
                SmallLabeled("Média", CalcMoney.brl(rmi["media"].doubleValue))
                SmallLabeled("Salário de benefício", CalcMoney.brl(rmi["salarioBeneficio"].doubleValue))
                SmallLabeled("Coeficiente", rmi["coeficiente"].doubleValue?.let { "${CalcMoney.number(it * (if (it <= 1) 100.0 else 1.0))}%" } ?: "—")
                SmallLabeled("RMI", CalcMoney.brl(rmi["rmi"].doubleValue))
                SmallLabeled("RMI reajustada", CalcMoney.brl(rmi["rmiReajustada"].doubleValue))
            }
        }
    }
    RowDivider()
}

/** Rótulo e valor em letra pequena (detalhes dentro de um bloco). */
@Composable
internal fun SmallLabeled(label: String, value: String) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Text(label, style = Orvya.type.caption, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        Spacer(Modifier.width(8.dp))
        Text(value, style = Orvya.type.caption.monospacedDigits(), color = Orvya.colors.graphite)
    }
}
