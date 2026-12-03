package net.orvya.feature.calculations.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.util.UUID
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormLabeledTextField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.CalcDates
import net.orvya.feature.calculations.data.RgpsDetail
import net.orvya.feature.calculations.data.RgpsLabels
import net.orvya.feature.calculations.data.RgpsReadingType
import net.orvya.kit.boolValue
import net.orvya.kit.doubleValue
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.iso
import net.orvya.kit.stringValue

private object RgpsArrears {
    val inputKeys = listOf("dadosProcesso", "opcoesCalculo", "beneficiosDevidos", "beneficiosPagos", "periodosBeneficioVantajoso", "descontos", "acrescimos", "outroDebitos", "honorarios", "honorariosContratuais", "multa")

    fun consectarios(): JsonElement = jo(
        "encadeamentoCorrecao" to js("MANUAL_EM_VIGOR_PREVIDENCIARIO"), "encadeamentoJuros" to js("MANUAL_EM_VIGOR_PREVIDENCIARIO"),
        "opcaoInicioSelicEc113" to js("DEZEMBRO_2021"), "opcaoTerminoSelicEc113" to js("DATA_ATUALIZACAO"),
    )

    fun newBenefit(): JsonElement = jo(
        "id" to js(UUID.randomUUID().toString().take(8).lowercase()), "especie" to JsonPrimitive(42), "nb" to js(""), "dib" to js(""), "dcb" to JsonNull,
        "dadosRmi" to jo("baseReajuste" to js("BENEFICIO_INDEPENDENTE"), "valor" to JsonNull), "dadosReajuste" to JsonObject(emptyMap()),
    )

    fun defaults(): Map<String, JsonElement> = mapOf(
        "dadosProcesso" to jo("numero" to js(""), "protocolo" to js(""), "citacao" to JsonNull, "transito" to JsonNull, "valorCausa" to JsonNull),
        "opcoesCalculo" to jo(
            "dataAtualizacao" to js(CalcDates.todaySP().iso.take(7)),
            "consectariosPrincipal" to consectarios(),
            "consectariosAcessorios" to consectarios(),
            "aplicarPrescricao" to JsonPrimitive(true),
            "criterioDeducaoAlcada" to js("VENCIDAS_MAIS_12_VINCENDAS"),
            "deduzirExcedenteAlcada" to JsonPrimitive(false),
        ),
        "beneficiosDevidos" to JsonArray(listOf(newBenefit())),
        "beneficiosPagos" to JsonArray(emptyList()),
        "periodosBeneficioVantajoso" to JsonArray(emptyList()),
        "descontos" to JsonArray(emptyList()),
        "acrescimos" to JsonArray(emptyList()),
        "outroDebitos" to JsonArray(emptyList()),
        "honorarios" to jo("baseIncidencia" to js("NAO_APURAR"), "descontarBeneficio" to JsonPrimitive(true), "aplicarFaixasArt85Cpc" to JsonPrimitive(false)),
        "multa" to jo("baseIncidencia" to js("NAO_APURAR")),
    )
}

/** RGPS Atrasados: liquidação de benefícios em atraso (devidos menos pagos) e valor da causa, pela Fábrica de Cálculos. */
@Composable
internal fun RgpsArrearsView(id: String?, valorCausa: Boolean = false, prefillMatterId: String? = null, prefillContactId: String? = null) {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val model = rememberRgpsModel(if (valorCausa) "VALOR_CAUSA" else "ATRASADOS", id) { RgpsArrears.defaults() }
    val previewer = rememberFilePreviewer()
    val readOnly = session.me?.isReadOnly == true
    val editable = model.editable(readOnly) && !model.isRunning
    val liquidation = model.currentKind == "ATRASADOS"

    LaunchedEffect(model) { model.start(session.client, prefillMatterId, prefillContactId) }

    RgpsEditorScaffold(
        model, if (liquidation) "RGPS Atrasados" else "Valor da causa", previewer,
        runLabel = if (liquidation) "Salvar e calcular" else "Salvar e apurar",
        onDuplicated = { newId -> navigator.push { RgpsArrearsView(newId) } },
        testTag = "calculations.rgps.atrasados.tela",
    ) {
        when {
            session.me?.flag("rgpsCalculations") != true -> CalcPlanUnavailable("Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
            model.id != null && model.detail == null -> {
                val e = model.loadError
                if (e != null) ErrorStateView(e) { model.load() } else LoadingStateView()
            }
            else -> RefreshBox(onRefresh = { if (!model.dirty) model.load() }) {
                OrvyaForm(Modifier.testTag("calculations.rgps.atrasados")) {
                    RgpsNoticesSection(model)
                    if (model.id == null) {
                        FormSection {
                            SegmentedControl(
                                listOf(ChoiceOption("ATRASADOS", "Liquidação dos atrasados"), ChoiceOption("VALOR_CAUSA", "Valor da causa (alçada)")),
                                model.kind, { model.kind = it },
                                Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("calculations.rgps.objetivo"),
                            )
                        }
                    }
                    RgpsLinksSection(model, RgpsReadingType.CALC_ATRASADOS, RgpsArrears.inputKeys, editable)
                    ProcessSection(model, editable, liquidation)
                    CorrectionSection(model, editable)
                    RgpsBenefitListSection(model, "beneficiosDevidos", "Benefícios devidos", paid = false, editable = editable)
                    RgpsBenefitListSection(model, "beneficiosPagos", "Benefícios pagos (a descontar)", paid = true, editable = editable)
                    if (liquidation) {
                        FeesSection(model, editable)
                        DebtsSection(model, editable)
                    }
                    val d = model.array("descontos").size
                    val a = model.array("acrescimos").size
                    val v = model.array("periodosBeneficioVantajoso").size
                    if (d + a + v > 0) {
                        EditorBanner(
                            "O arquivo da Fábrica trouxe $d desconto(s), $a acréscimo(s) e $v período(s) de benefício mais vantajoso. Eles seguem no cálculo; para revisá-los, reabra-o na Fábrica.",
                            StatusTone.INFO, "info",
                        )
                    }
                    if (liquidation) RgpsArrearsResultSection(model.detail) else RgpsCauseResultSection(model.detail)
                    RgpsOutputsSection(model, previewer)
                }
            }
        }
    }
}

@Composable
private fun ProcessSection(model: RgpsEditorModel, editable: Boolean, liquidation: Boolean) {
    FormSection("Processo", modifier = Modifier.calcDisabled(!editable)) {
        FormTextField(
            "Número do processo", model.text("dadosProcesso.numero"), { model.set("dadosProcesso.numero", js(it.trim().take(25))) },
            Modifier.testTag("calculations.rgps.cnj"), keyboardType = KeyboardType.Text,
        )
        CalcDateField("Ajuizamento", model.date("dadosProcesso.protocolo"), { model.setRequiredDate("dadosProcesso.protocolo", it) }, allowsClear = false)
        if (liquidation) CalcDateField("Citação", model.date("dadosProcesso.citacao"), { model.setDate("dadosProcesso.citacao", it) })
        CalcDateField("Trânsito em julgado", model.date("dadosProcesso.transito"), { model.setDate("dadosProcesso.transito", it) })
        CalcDecimalField("Valor da causa", model.money("dadosProcesso.valorCausa"), { model.setMoney("dadosProcesso.valorCausa", it) })
    }
}

@Composable
private fun CorrectionSection(model: RgpsEditorModel, editable: Boolean) {
    val sameAccessories = model.value("opcoesCalculo.consectariosPrincipal") == model.value("opcoesCalculo.consectariosAcessorios")
    FormSection("Correção monetária e juros", modifier = Modifier.calcDisabled(!editable)) {
        RgpsMonthField("Atualizar até", model.choice("opcoesCalculo.dataAtualizacao", "")) { model.setChoice("opcoesCalculo.dataAtualizacao", it) }
        CalcDateField("Início das diferenças", model.date("opcoesCalculo.inicioDiferencas"), { model.setDate("opcoesCalculo.inicioDiferencas", it) })
        CalcDateField("Término das diferenças", model.date("opcoesCalculo.terminoDiferencas"), { model.setDate("opcoesCalculo.terminoDiferencas", it) })
        Consectarios(model, "Principal", "opcoesCalculo.consectariosPrincipal")
        FormToggle("Acessórios com os mesmos critérios do principal", sameAccessories, { on ->
            if (on) model.set("opcoesCalculo.consectariosAcessorios", model.value("opcoesCalculo.consectariosPrincipal"))
            else model.set("opcoesCalculo.consectariosAcessorios.encadeamentoJuros", js("SEM_JUROS"))
        })
        if (!sameAccessories) Consectarios(model, "Acessórios (honorários, multa e outros débitos)", "opcoesCalculo.consectariosAcessorios")
        CalcOptionPicker("Critério da alçada", RgpsLabels.criterioAlcada, model.choice("opcoesCalculo.criterioDeducaoAlcada", "VENCIDAS_MAIS_12_VINCENDAS"), { model.setChoice("opcoesCalculo.criterioDeducaoAlcada", it) })
        CalcDecimalField("Acordo (% pago)", model.percent("opcoesCalculo.percentualAcordo"), { model.setPercent("opcoesCalculo.percentualAcordo", it) }, money = false, prompt = "Sem acordo")
        FormToggle("Aplicar a prescrição quinquenal", model.bool("opcoesCalculo.aplicarPrescricao"), { model.setBool("opcoesCalculo.aplicarPrescricao", it) })
        FormToggle("Deduzir o excedente de alçada (renúncia)", model.bool("opcoesCalculo.deduzirExcedenteAlcada"), { model.setBool("opcoesCalculo.deduzirExcedenteAlcada", it) })
    }
}

@Composable
private fun Consectarios(model: RgpsEditorModel, title: String, path: String) {
    val correcao = model.value("$path.encadeamentoCorrecao").stringValue
    val juros = model.value("$path.encadeamentoJuros").stringValue
    CalcNote(title, Orvya.colors.ink, Orvya.type.subheadline.w(FontWeight.SemiBold))
    CalcOptionPicker(
        "Correção monetária", RgpsLabels.encadeamentoCorrecao.filter { it.value != "CONFIGURADO_MANUALMENTE" || correcao == "CONFIGURADO_MANUALMENTE" },
        model.choice("$path.encadeamentoCorrecao", "MANUAL_EM_VIGOR_PREVIDENCIARIO"), { model.setChoice("$path.encadeamentoCorrecao", it) },
    )
    CalcOptionPicker(
        "Juros de mora", RgpsLabels.encadeamentoJuros.filter { it.value != "CONFIGURADO_MANUALMENTE" || juros == "CONFIGURADO_MANUALMENTE" },
        model.choice("$path.encadeamentoJuros", "MANUAL_EM_VIGOR_PREVIDENCIARIO"), { model.setChoice("$path.encadeamentoJuros", it) },
    )
    CalcOptionPicker("SELIC (EC 113/2021): início", RgpsLabels.inicioSelic, model.choice("$path.opcaoInicioSelicEc113", "DEZEMBRO_2021"), { model.setChoice("$path.opcaoInicioSelicEc113", it) })
    CalcOptionPicker("SELIC: término", RgpsLabels.terminoSelic, model.choice("$path.opcaoTerminoSelicEc113", "DATA_ATUALIZACAO"), { model.setChoice("$path.opcaoTerminoSelicEc113", it) })
    if (correcao == "CONFIGURADO_MANUALMENTE" || juros == "CONFIGURADO_MANUALMENTE") {
        CalcNote("Encadeamento configurado manualmente no arquivo da Fábrica: os períodos seguem como vieram.", style = Orvya.type.caption)
    }
}

@Composable
private fun FeesSection(model: RgpsEditorModel, editable: Boolean) {
    val base = model.value("honorarios.baseIncidencia").stringValue ?: "NAO_APURAR"
    val proportional = base == "VALOR_DA_CONDENACAO" || base == "VALOR_DA_CAUSA"
    val multa = model.value("multa.baseIncidencia").stringValue ?: "NAO_APURAR"
    val multaProp = multa == "VALOR_DA_CONDENACAO" || multa == "VALOR_DA_CAUSA"
    FormSection("Honorários e multa", modifier = Modifier.calcDisabled(!editable)) {
        CalcOptionPicker("Honorários sobre", RgpsLabels.baseHonorarios, base, { model.setChoice("honorarios.baseIncidencia", it) })
        if (proportional) {
            CalcDecimalField("Percentual", model.percent("honorarios.percentual"), { model.setPercent("honorarios.percentual", it) }, money = false)
            CalcDateField("Termo final", model.date("honorarios.termoFinal"), { model.setDate("honorarios.termoFinal", it) })
            CalcDateField("Data da sentença", model.date("honorarios.dataSentenca"), { model.setDate("honorarios.dataSentenca", it) })
            CalcDecimalField("Limite (R$)", model.money("honorarios.limite"), { model.setMoney("honorarios.limite", it) })
            CalcDecimalField("Limite em salários mínimos", model.money("honorarios.limiteEmSalariosMinimos"), { model.setMoney("honorarios.limiteEmSalariosMinimos", it) }, money = false)
            FormToggle("Descontar os benefícios pagos da base", model.bool("honorarios.descontarBeneficio"), { model.setBool("honorarios.descontarBeneficio", it) })
            FormToggle("Faixas do art. 85, § 3º, do CPC", model.bool("honorarios.aplicarFaixasArt85Cpc"), { model.setBool("honorarios.aplicarFaixasArt85Cpc", it) })
        }
        if (base == "VALOR_ARBITRADO") {
            CalcDecimalField("Valor arbitrado", model.money("honorarios.valorArbitrado"), { model.setMoney("honorarios.valorArbitrado", it) })
            CalcDateField("Data do arbitramento", model.date("honorarios.dataArbitramento"), { model.setDate("honorarios.dataArbitramento", it) })
        }
        FormToggle("Destacar os honorários contratuais do resultado", model.bool("honorariosContratuais.destacar"), { model.setBool("honorariosContratuais.destacar", it) })
        if (model.value("honorariosContratuais.destacar").boolValue == true) {
            CalcDecimalField("Honorários contratuais (%)", model.percent("honorariosContratuais.percentual"), { model.setPercent("honorariosContratuais.percentual", it) }, money = false)
        }
        CalcOptionPicker("Multa sobre", RgpsLabels.baseHonorarios, multa, { model.setChoice("multa.baseIncidencia", it) })
        if (multaProp) {
            CalcDecimalField("Percentual da multa", model.percent("multa.percentual"), { model.setPercent("multa.percentual", it) }, money = false)
            CalcDecimalField("Limite da multa (R$)", model.money("multa.limite"), { model.setMoney("multa.limite", it) })
        }
        if (multa == "VALOR_ARBITRADO") {
            CalcDecimalField("Valor arbitrado da multa", model.money("multa.valorArbitrado"), { model.setMoney("multa.valorArbitrado", it) })
            CalcDateField("Data do arbitramento da multa", model.date("multa.dataArbitramento"), { model.setDate("multa.dataArbitramento", it) })
        }
    }
}

@Composable
private fun DebtsSection(model: RgpsEditorModel, editable: Boolean) {
    val items = model.array("outroDebitos")
    FormSection("Outros débitos", footer = "Custas, multas e outros valores corrigidos pelo critério das condenações em geral.", modifier = Modifier.calcDisabled(!editable)) {
        items.forEachIndexed { i, item ->
            CalcDisclosure(
                "${item["descricao"].stringValue?.ifEmpty { null } ?: "Débito ${i + 1}"} · ${CalcMoney.brl(item["valor"].doubleValue)}",
                actions = if (editable) listOf(MenuItem("Remover", icon = "trash", destructive = true) {
                    model.setArray("outroDebitos", model.array("outroDebitos").filterIndexed { j, _ -> j != i })
                }) else emptyList(),
            ) {
                CalcDateField("Data", model.date("outroDebitos.$i.data"), { model.setRequiredDate("outroDebitos.$i.data", it) }, allowsClear = false)
                CalcDecimalField("Valor", model.money("outroDebitos.$i.valor"), { model.setMoney("outroDebitos.$i.valor", it) })
                FormTextField("Descrição", model.text("outroDebitos.$i.descricao"), { model.setText("outroDebitos.$i.descricao", it, 200) })
                CalcDateField("Juros desde", model.date("outroDebitos.$i.inicioJuros"), { model.setDate("outroDebitos.$i.inicioJuros", it) })
                FormToggle("Entra na base de honorários e multa", model.bool("outroDebitos.$i.baseHonorariosMulta"), { model.setBool("outroDebitos.$i.baseHonorariosMulta", it) })
            }
        }
        if (editable) {
            AddFieldButton("Incluir débito") {
                model.setArray("outroDebitos", items + jo("data" to js(""), "valor" to JsonNull, "descricao" to js("")))
            }
        }
    }
}

/** Competência "AAAA-MM" num campo "MM/AAAA". */
@Composable
internal fun RgpsMonthField(title: String, value: String, onChange: (String) -> Unit) {
    var text by remember { mutableStateOf(CalcMoney.ym(value).let { if (it == "—") "" else it }) }
    FormLabeledTextField(
        title, text,
        { raw ->
            val clean = raw.filter { it.isDigit() || it == '/' }.take(7)
            text = clean
            val p = clean.split("/")
            val m = p.getOrNull(0)?.toIntOrNull()
            if (p.size == 2 && p[0].length == 2 && p[1].length == 4 && m != null && m in 1..12) onChange("${p[1]}-${p[0]}")
        },
        placeholder = "MM/AAAA",
        keyboardType = KeyboardType.Text,
    )
}

/** Benefícios devidos ou pagos: cada um com espécie, NB, DIB, DCB, RMI e os ajustes de reajuste. */
@Composable
private fun RgpsBenefitListSection(model: RgpsEditorModel, path: String, title: String, paid: Boolean, editable: Boolean) {
    val navigator = LocalNavigator.current
    val items = model.array(path)
    val name = if (paid) "Benefício pago" else "Benefício devido"
    FormSection(title, footer = if (paid) "Administrativos ou por tutela, recebidos no período." else null) {
        items.forEachIndexed { i, b ->
            ListRow(
                onClick = { navigator.push { RgpsBenefitEditor(model, "$path.$i", "$name ${i + 1}", paid, editable) } },
                actions = if (editable) listOf(MenuItem("Remover", icon = "trash", destructive = true) {
                    model.setArray(path, model.array(path).filterIndexed { j, _ -> j != i })
                }) else emptyList(),
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("$name ${i + 1}", style = Orvya.type.body, color = Orvya.colors.ink)
                    Text(
                        "${RgpsLabels.especieLabel(b["especie"].intValue)} · DIB ${CalcMoney.date(b["dib"].stringValue)} · RMI ${CalcMoney.brl(b["dadosRmi"]["valor"].doubleValue)}",
                        style = Orvya.type.caption, color = Orvya.colors.graphite,
                    )
                }
                Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
            }
            RowDivider()
        }
        if (editable) {
            AddFieldButton(if (paid) "Incluir benefício pago" else "Incluir benefício devido") { model.setArray(path, items + RgpsArrears.newBenefit()) }
        }
    }
}

@Composable
private fun RgpsBenefitEditor(model: RgpsEditorModel, path: String, title: String, paid: Boolean, editable: Boolean) {
    fun k(key: String) = "$path.$key"
    val dib = model.value(k("dib")).stringValue ?: ""
    OrvyaScreen(title = title) {
        OrvyaForm(Modifier.calcDisabled(!editable)) {
            FormSection {
                FormPicker(
                    "Espécie", listOf(ChoiceOption(0, "Escolha")) + RgpsLabels.especies.map { ChoiceOption(it.first, "${it.first} — ${it.second}") },
                    model.int(k("especie")) ?: 0, { model.set(k("especie"), if (it == 0) JsonNull else JsonPrimitive(it)) },
                )
                FormTextField("NB", model.text(k("nb")), { model.setText(k("nb"), it, 20) }, keyboardType = KeyboardType.Text)
                CalcDateField("DIB", model.date(k("dib")), { model.setRequiredDate(k("dib"), it) }, allowsClear = false)
                CalcDateField("DCB", model.date(k("dcb")), { model.setDate(k("dcb"), it) })
                CalcDecimalField("RMI", model.money(k("dadosRmi.valor")), { model.setMoney(k("dadosRmi.valor"), it) })
                CalcOptionPicker("Base de reajuste", RgpsLabels.baseReajuste, model.choice(k("dadosRmi.baseReajuste"), "BENEFICIO_INDEPENDENTE"), { model.setChoice(k("dadosRmi.baseReajuste"), it) })
                CalcDecimalField("Índice de reposição do teto (IRT)", model.money(k("dadosRmi.irt")), { model.setMoney(k("dadosRmi.irt"), it) }, money = false)
                CalcDateField("Computar a partir de", model.date(k("dadosReajuste.computarAPartirDe")), { model.setDate(k("dadosReajuste.computarAPartirDe"), it) })
                if (model.value(k("dadosRmi.baseReajuste")).stringValue == "SB_ORIGINARIO") {
                    CalcDecimalField("Salário de benefício", model.money(k("dadosRmi.sb")), { model.setMoney(k("dadosRmi.sb"), it) })
                    CalcDecimalField("Coeficiente (%)", model.percent(k("dadosRmi.coeficiente")), { model.setPercent(k("dadosRmi.coeficiente"), it) }, money = false)
                }
            }
            FormSection("Reajuste, abono e acumulação") {
                CalcDateField("Início do adicional de 25%", model.date(k("dadosReajuste.inicioAdicional25PorCento")), { model.setDate(k("dadosReajuste.inicioAdicional25PorCento"), it) })
                CalcDateField("Referência do 1º reajuste", model.date(k("dadosReajuste.referenciaPrimeiroReajuste")), { model.setDate(k("dadosReajuste.referenciaPrimeiroReajuste"), it) })
                CalcDecimalField("Piso (% do mínimo)", model.percent(k("dadosReajuste.percentualPiso")), { model.setPercent(k("dadosReajuste.percentualPiso"), it) }, money = false)
                CalcOptionalPicker("Abono nas extremidades", RgpsLabels.criterioAbono, model.optionalText(k("dadosReajuste.criterioApuracaoAbono")), { model.setOptionalText(k("dadosReajuste.criterioApuracaoAbono"), it) })
                FormToggle("Limitar a base de reajuste ao teto", model.bool(k("dadosReajuste.limitarBaseReajuste")), { model.setBool(k("dadosReajuste.limitarBaseReajuste"), it) })
                FormToggle("Apurar a antecipação do abono", model.bool(k("dadosReajuste.anteciparAbono")), { model.setBool(k("dadosReajuste.anteciparAbono"), it) })
                FormToggle("Acumulação (EC 103, art. 24, § 2º)", model.bool(k("dadosReajuste.acumulacaoEc103")), { model.setBool(k("dadosReajuste.acumulacaoEc103"), it) })
                if (paid) {
                    FormToggle("Limitar os descontos ao benefício devido", model.bool(k("dadosReajuste.limitarDescontos")), { model.setBool(k("dadosReajuste.limitarDescontos"), it) })
                    FormToggle("Reconstituir o desconto administrativo por acumulação", model.bool(k("dadosReajuste.reconstituirDescontoAdmAcumulacao")), { model.setBool(k("dadosReajuste.reconstituirDescontoAdmAcumulacao"), it) })
                }
                if (dib.isNotEmpty() && dib < "1992-07-01") FormToggle("Reajustes da OS 121 do INSS", model.bool(k("dadosReajuste.aplicarOs121")), { model.setBool(k("dadosReajuste.aplicarOs121"), it) })
                if (dib.isNotEmpty() && dib < "1991-09-01") FormToggle("Reajuste de 147,06% em set/91", model.bool(k("dadosReajuste.aplicarReajuste147EmSet91")), { model.setBool(k("dadosReajuste.aplicarReajuste147EmSet91"), it) })
            }
        }
    }
}

// MARK: - Resultados

@Composable
private fun RgpsArrearsResultSection(detail: RgpsDetail?) {
    val d = detail ?: return
    val r = d.result ?: return
    if (d.status != "COMPUTED") return
    val rows = listOf(
        "Atrasados (principal e juros)" to r["atrasados"]["valorDevido"],
        "Honorários de sucumbência" to r["honorarios"]["valorDevido"],
        "Multa" to r["multa"]["valorDevido"],
        "Outros débitos" to r["outrosDebitos"]["valorDevido"],
    )
    val footer = listOfNotNull(
        "Atualizado até ${CalcMoney.ym(r["dataAtualizacao"].stringValue)}",
        r["marcoPrescricional"].stringValue?.let { "marco prescricional ${CalcMoney.date(it)}" },
        r["inicioDiferencas"].stringValue?.let { "diferenças de ${CalcMoney.date(it)} a ${CalcMoney.date(r["terminoDiferencas"].stringValue)}" },
    ).joinToString(" · ")
    FormSection("Resultado da liquidação", footer = footer) {
        r["alerta"].list.mapNotNull { it.stringValue }.forEach { a ->
            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp), verticalAlignment = Alignment.Top) {
                Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusWarning, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(a, style = Orvya.type.footnote, color = Orvya.colors.statusWarning)
            }
        }
        rows.filter { (it.second["total"].doubleValue ?: 0.0) != 0.0 }.forEach { ValueRow(it.first, it.second) }
        ValueRow("Total devido", r["totalDevido"], bold = true)
        val hc = r["honorariosContratuais"]
        if (hc != null && hc !is JsonNull) {
            CalcNote(
                "Honorários contratuais (${CalcMoney.number((hc["percentual"].doubleValue ?: 0.0) * 100)}%): ${CalcMoney.brl(hc["honorarios"]["total"].doubleValue)} · parte autora: ${CalcMoney.brl(hc["autor"]["total"].doubleValue)}",
                Orvya.colors.ink, Orvya.type.subheadline,
            )
        }
        val rra = r["atrasados"]["dadosRra"]
        if (rra != null && rra !is JsonNull) {
            CalcNote(
                "Rendimentos recebidos acumuladamente: ${rra["mesesAnteriores"].intValue ?: 0} meses de exercícios anteriores (${CalcMoney.brl(rra["totalAnteriores"].doubleValue)}) e ${rra["mesesCorrente"].intValue ?: 0} do exercício corrente (${CalcMoney.brl(rra["totalCorrente"].doubleValue)}).",
            )
        }
        val alcada = r["dadosAlcada"]
        if (alcada != null && alcada !is JsonNull) {
            CalcNote(
                "Valor da causa (alçada): ${CalcMoney.brl(alcada["valorAlcada"].doubleValue)}${alcada["deducao"]["limite"].doubleValue?.let { " · limite de 60 salários mínimos: ${CalcMoney.brl(it)}" } ?: ""}",
                Orvya.colors.ink, Orvya.type.subheadline,
            )
        } else {
            r["motivoAlcadaNaoApurada"].stringValue?.let { CalcNote(it) }
        }
        val table = r["atrasados"]["tabelaAtualizacao"].list
        if (table.isNotEmpty()) {
            CalcDisclosure("Tabela de atualização (${table.size} competências)") {
                table.forEach { l ->
                    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Row {
                            Text(CalcMoney.ym(l["competencia"].stringValue), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                            Text(CalcMoney.brl(l["valorDevido"].doubleValue), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
                        }
                        Text(
                            "Principal ${CalcMoney.brl(l["principal"].doubleValue)} · índice ${CalcMoney.number(l["indice"].doubleValue, 6)} · atualizado ${CalcMoney.brl(l["principalAtualizado"].doubleValue)} · juros ${CalcMoney.brl(l["valorJurosMora"].doubleValue)} · SELIC ${CalcMoney.brl(l["valorSelic"].doubleValue)}",
                            style = Orvya.type.caption2, color = Orvya.colors.graphite,
                        )
                    }
                }
            }
        }
        val devidos = r["beneficiosDevidos"].list
        if (devidos.isNotEmpty()) {
            CalcNote("Benefícios devidos: ${devidos.joinToString("; ") { RgpsLabels.especieLabel(it["beneficio"]["especie"].intValue) }}.", style = Orvya.type.caption)
        }
    }
}

@Composable
private fun ValueRow(label: String, v: JsonElement?, bold: Boolean = false) {
    val style = if (bold) Orvya.type.body.w(FontWeight.SemiBold) else Orvya.type.body
    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row {
            Text(label, style = style, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            Text(CalcMoney.brl(v["total"].doubleValue), style = style.monospacedDigits(), color = Orvya.colors.ink)
        }
        Text(
            "Principal ${CalcMoney.brl(v["principal"].doubleValue)} · juros ${CalcMoney.brl(v["jurosMora"].doubleValue)} · SELIC ${CalcMoney.brl(v["selic"].doubleValue)}",
            style = Orvya.type.caption, color = Orvya.colors.graphite,
        )
    }
    RowDivider()
}

@Composable
private fun RgpsCauseResultSection(detail: RgpsDetail?) {
    val d = detail ?: return
    val r = d.result ?: return
    if (d.status != "COMPUTED") return
    val situacao = r["situacao"].stringValue ?: "indisponivel"
    FormSection(
        "Valor da causa", footer = "Vencidas até o ajuizamento, atualizadas, mais 12 vincendas (CPC, art. 292, §§ 1º e 2º).",
        modifier = Modifier.testTag("calculations.rgps.valorCausa"),
    ) {
        Row(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
            StatusBadge(
                RgpsLabels.valorCausaSituacao[situacao] ?: situacao,
                when (situacao) {
                    "acima" -> StatusTone.WARNING
                    "indisponivel" -> StatusTone.NEUTRAL
                    else -> StatusTone.SUCCESS
                },
            )
        }
        if (situacao != "indisponivel") {
            LabeledRow("Valor da causa", CalcMoney.brl(r["valor"].doubleValue))
            LabeledRow("Limite dos JEF (60 salários mínimos)", CalcMoney.brl(r["limite"].doubleValue))
            LabeledRow("Excedente", CalcMoney.brl(r["excedente"].doubleValue))
        } else {
            r["motivoNaoApurada"].stringValue?.let { CalcNote(it, style = Orvya.type.body) }
        }
    }
}
