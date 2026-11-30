# Paridade iOS — Financeiro, Honorários e Cobranças

Grupo: Financeiro (`frontend/apps/web/src/modules/financial`), Honorários e despesas (`.../billing`) e Cobranças do
escritório aos seus clientes (`.../charges`, `financial/charge-provider`). Contratos conferidos em
`backend/app/Modules/{Financial,Billing,Asaas,Efi,Charges}` e `Office › billing-settings` em 28/11/2026.

Abreviações das colunas:

- **Perfil/plano**: `fin` = `financial.access` (`canAccessFinancial`); `hon` = `honoraries.access`; `adm` = administrador;
  plano `financial`/`billing` = função do plano (`features`). Escrita some no modo somente leitura.
- **Implementação**: arquivos em `ios/Orvya/Features/Financial/` (UI) e `ios/OrvyaKit/Sources/OrvyaKit/` (dados).
  `FinancialService` (FS), `FinancialBillingService` (FBS), `FinancialChargesService` (FCS).
- **Teste**: `FinancialDecodingTests` (DEC, unidade), `FinancialIntegrationTests` (INT, backend do CI),
  `FinancialFlowTests` (UI, XCUITest contra o backend do CI).
- **Evidência**: preenchida com o link da execução do CI quando o teste rodar; até lá, a situação é `implementado`.

## Navegação e acesso

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Item Financeiro no menu (fin, ou hon + plano billing) | fin / hon+billing | Menu › Financeiro (ou Honorários e despesas) | `/auth/me` (`membership`, `features`) | Shell `MoreView` (base) + `FinancialHomeView` | UI `testCollaboratorDoesNotSeeFinancial` | — | implementado |
| Abas Lançamentos, Faturas, Honorários, Fluxo de caixa, Configurações conforme permissão e plano | fin; plano financial/billing | Faixa de abas no topo do Financeiro | — | `FinancialHomeView.swift` (`FinSection.visible`) | UI `testTabsCashFlowBillsAndSettings` | — | implementado |
| "Acesso restrito" sem financeiro; "Função fora do plano" | — | Estado vazio com cadeado | 403 `FORBIDDEN`/`FEATURE_DISABLED` | `FinLockedView`, `ErrorStateView` | INT `testProfilesWithoutFinancialAccessAreDenied` | — | implementado |
| Honorários para quem só tem `honoraries.access` | hon + billing | `HonorariesView` | `/honoraries`, `/expenses` | `HonorariesView.swift` | INT `testHonorariesSuccessAndExpensesWithAttachments` | — | implementado |
| Modo somente leitura esconde ações de escrita | todos | Botões de criar/editar/excluir ocultos ou desabilitados | 403 `TENANT_READ_ONLY` | `FinAccess.readOnly` em todas as telas | — | — | implementado |

## Lançamentos

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lista por cursor ordenada por vencimento | fin | Lista com rolagem infinita e puxar para atualizar | `GET /financial/entries` (`limit`, `cursor`) | FS `entries`; `FinEntries.swift` (`FinCursorList`) | DEC `testEntriesPageDecodesDatesMoneyAndTotals`; INT `testEntryFullFlowWithSettleAndAttachments` | — | implementado |
| Navegação por mês | fin | `‹ mês ›` no topo | `from`/`to` | `FinMonthNav`, `FinEntryListFilters.api` | DEC `testEntryQueryAndUpdateBody` | — | implementado |
| Busca (descrição, documento, contato) | fin | `.searchable` com espera de 300 ms | `q` | `FinEntriesSection` | INT `testEntryFullFlowWithSettleAndAttachments` | — | implementado |
| Filtros conta, categoria (com filhas), centro de custo, tipo, situação + etiquetas removíveis | fin | Sheet "Filtros dos lançamentos" e etiquetas | `accountId`, `categoryId`, `costCenterId`, `direction`, `status` | `FinEntryFiltersSheet`, `activeChips` | DEC `testEntryQueryAndUpdateBody` | — | fora do iOS: o botão Filtros saiu do Financeiro a pedido do dono do produto (30/11/2026); ficam as etiquetas removíveis dos filtros que chegam por link |
| Saldo atual e previsto das contas ativas | fin | Indicador "Saldo" | `GET /financial/accounts` (`balance`, `forecastBalance`) | `FinEntriesSection.kpis` | DEC `testAccountsCategoriesAndCostCenters` | — | implementado |
| Totais do período: realizado, a receber, a pagar (com contagem) | fin | Indicadores | `totals` da lista | `FinEntriesSection.kpis` | DEC `testEntriesPageDecodesDatesMoneyAndTotals` | — | implementado |
| Linha: vencimento, data da baixa, descrição, ícones de transferência/recorrência, fatura nº, documento, centro de custo, contato, categoria, conta (quando há mais de uma), valor, situação, boleto | fin | `FinEntryRow` | `Entry` | `FinEntries.swift` | DEC | — | implementado |
| Estado vazio "Organize o financeiro do escritório" com Adicionar | fin | `ContentUnavailableView` com menu Adicionar | `GET /financial/entries?limit=1` | `FinEntriesSection` | — | — | implementado |
| Menu Adicionar: Honorário (plano billing), Outras Entradas, Saída, Transferência | fin | Botão `+` (`financial.novo`) | — | `FinEntriesSection.addMenu` | UI `testCreateSettleAndDeleteIncomeEntry` | — | implementado |
| Formulário de entrada/saída (situação, vencimento, baixa, tipo, contato, descrição, valor, documento, categoria, centro, conta, processo) | fin | Sheet com `Form` | `POST /financial/entries` | `FinEntryFormView` | INT `testEntryFullFlowWithSettleAndAttachments`; UI `testCreateSettleAndDeleteIncomeEntry` | — | implementado |
| Categoria padrão pelo tipo (honorário, adiantamento, despesa) e conta padrão | fin | Preenchimento automático | `defaultFor`, `isDefault` | `FinEntryFormView.applyDefaultCategory` | — | — | implementado |
| Opções de categoria: ativas que aceitam lançamento, filhas indentadas | fin | `Picker` | `GET /financial/categories` | `FinCategoryList.entryOptions` | DEC `testAccountsCategoriesAndCostCenters` | — | implementado |
| Repetir mensalmente (12 ocorrências) | fin | Toggle na criação | `recurringMonthly`, `createdIds` | `FinEntryFormView` | INT `testRecurringSeriesAndDeleteFollowing` | — | implementado |
| Editar lançamento; escopo "somente este / este e os próximos" na série | fin | Sheet de edição | `PUT /financial/entries/{id}` (`scope`) | FS `updateEntry`; `FinEntryFormView` | DEC `testEntryQueryAndUpdateBody`; INT | — | implementado |
| Avisos: transferência não editável; lançamento de fatura (valor e contato seguem a fatura) | fin | Faixas no formulário e no detalhe | `ENTRY_IS_TRANSFER`, `ENTRY_FROM_BILL` | `FinEntryFormView`, `FinEntryDetailView` | INT `testTransferCreatesBothSidesAndIsNotEditable` | — | implementado |
| Salvar e emitir boleto (entrada a receber em conta credenciada), com nova tentativa só da cobrança | fin | Botão no formulário; tela "Cobrança emitida" | `POST /financial/entries/{id}/charge` | `FinEntryFormView.emit`, `FinChargeResultSheet` | INT `testChargesWithSimulatedProvider` | — | implementado |
| Ver cobrança do lançamento (situação, linha digitável, Pix copia e cola, link, boleto) | fin | Seção "Cobrança" com QR Code do Pix e copiar (o compartilhar saiu em 30/11/2026) | campos `charge*` do lançamento | `FinChargeInfoSection`, `FinQRCode`, `FinCopyRow` | DEC `testEntryDetailWithChargeAndBill` | — | implementado |
| Painel do lançamento (`?entry=`) com dados e ações | fin | `FinEntryDetailView` (push) | `GET /financial/entries/{id}` | `FinEntryDetail.swift` | UI `testEntryDetailShowsAttachmentsAndActions` | — | implementado |
| Registrar baixa (data + conta) / Marcar como recebida ou paga | fin | Swipe, menu de contexto e detalhe → sheet de baixa | `POST .../settle` | `FinSettleSheet` | INT; UI `testCreateSettleAndDeleteIncomeEntry` | — | implementado |
| Desfazer baixa com confirmação | fin | Swipe/menu/detalhe + `confirmationDialog` | `POST .../unsettle` | `FinEntriesSection`, `FinEntryDetailView` | INT | — | implementado |
| Excluir (confirmação; série: este ou este e os próximos; transferência apaga os dois lados; bloqueio de fatura) | fin | Swipe/menu/detalhe + diálogo | `DELETE /financial/entries/{id}?scope=` | `finEntryDeleteDialog` | INT `testRecurringSeriesAndDeleteFollowing`, `testTransferCreatesBothSidesAndIsNotEditable` | — | implementado |
| Anexos: enviar (até 20, 25 MB), baixar, excluir | fin | Seção "Anexos" com Arquivos/Fotos/câmera, Quick Look, swipe para excluir | `POST/GET/DELETE .../attachments` | FS `addEntryAttachments`…; `FinEntryDetailView` | INT `testEntryFullFlowWithSettleAndAttachments` | — | implementado |
| Anexos em lote (baixar/excluir vários) | fin | Um por vez no detalhe (Quick Look compartilha/salva) | mesmos | `FinEntryDetailView` | — | — | adaptado: no iPhone a lista de anexos é curta e cada anexo abre no Quick Look; exclusão por swipe |
| Lote: selecionar todos do filtro (carrega pelo cursor com `limit=100`) | fin | Modo seleção + "Selecionar todos" | `GET /financial/entries` | FS `allEntries`; `FinEntriesSection.selectAll` | — | — | implementado |
| Lote: Registrar baixas (data/conta uma vez), Desfazer baixas, Excluir lançamentos | fin | Barra de ações do modo seleção | `settle`, `unsettle`, `DELETE` por linha | `FinEntriesSection.runBulk` | — | — | implementado |
| Resumo por situação (card da área de trabalho) | fin | Serviço disponível | `GET /financial/entries/summary` | FS `entriesSummary` | INT | — | implementado |

## Transferências

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Adicionar transferência (origem ≠ destino, data, valor, descrição, documento, responsável) | fin | Sheet "Adicionar transferência" | `POST /financial/transfers` | `FinTransferFormView` | INT `testTransferCreatesBothSidesAndIsNotEditable`, `testTransferToSameAccountIsRejected` | — | implementado |
| Salvar e adicionar outra | fin | Botão no formulário | idem | `FinTransferFormView.save(another:)` | — | — | implementado |
| Consultar/excluir transferência | fin | Detalhe do lançamento (exclusão apaga os dois lados) | `GET/DELETE /financial/transfers/{id}` | FS `transfer`, `deleteTransfer` | INT | — | implementado |

## Faturas

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Alternar "A faturar" / "Faturas emitidas" | fin + financial | `Picker` segmentado | — | `FinBillsSection` | UI `testTabsCashFlowBillsAndSettings` | — | implementado |
| A faturar por cliente (honorários, despesas, total, itens) com busca e totais | fin + financial | Lista com busca | `GET /financial/to-bill` | `FinToBillListView` | INT `testHonoraryBillLifecycle` | — | implementado |
| Itens do cliente com seleção (honorários vencidos marcados; todas as despesas) | fin + financial | Lista com marcação e "Todos/Limpar" | `GET /financial/to-bill/{clientId}` | `FinToBillClientView` | DEC `testBillsPreviewAndToBill`; INT | — | implementado |
| Gerar fatura (vencimento, observações, prévia das retenções e Simples Nacional) | fin + financial | Sheet "Gerar fatura" | `POST /financial/bills/preview`, `POST /financial/bills` | `FinGenerateBillSheet` | INT `testHonoraryBillLifecycle` | — | implementado |
| Faturas emitidas do mês, filtro por situação, busca por cliente ou número, totais | fin + financial | Lista com mês e busca | `GET /financial/bills` | `FinIssuedBills` | DEC; INT | — | adaptado: sem o filtro por situação (saiu em 30/11/2026, decisão do dono do produto) |
| Detalhe da fatura: cliente, datas, conta, itens, retenções, líquido, observações, cobrança | fin + financial | `FinBillDetailView` (push) | `GET /financial/bills/{id}` | `FinBills.swift` | INT | — | implementado |
| Marcar paga (data/conta), Desfazer pagamento, Cancelar fatura (confirmações) | fin + financial | Ações do detalhe, swipe e menu | `mark-paid`, `reopen`, `cancel` | `FinBillDetailView.act` | INT `testHonoraryBillLifecycle` | — | implementado |
| Emitir boleto/PIX da fatura; aviso para credenciar a conta | fin + financial | Botão no detalhe → "Cobrança emitida" | `POST /financial/bills/{id}/charge` | `FinBillDetailView.emit` | — | — | implementado |
| Imprimir PDF agrupada/separada | fin + financial | Menu Imprimir → Quick Look (imprimir/compartilhar) | `GET /financial/bills/{id}/pdf?layout=` | FS `billPDF` | INT `testHonoraryBillLifecycle` | — | implementado |
| Lote: baixar faturas agrupadas/separadas, marcar como pagas, desfazer pagamentos, cancelar | fin + financial | Modo seleção; PDFs numa folha de compartilhamento (`FinFilesSheet`) | por linha | `FinIssuedBills.bulk`, `downloadPDFs` | — | — | implementado |

## Fluxo de caixa

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Ano ‹ ›, filtro por conta e centro de custo | fin + financial | Cabeçalho da tela | `GET /financial/cash-flow` (`year`, `accountIds`, `costCenterIds`) | `FinCashFlowSection` | INT `testCashFlowAndExport` | — | implementado |
| Grade anual com janela de 5 meses (passado realizado, atual realizado e previsto, futuro previsto) | fin + financial | Um mês por vez, escolhido numa faixa de meses; mesma regra realizado/previsto | idem | `FinCashFlowSection.monthContent` | DEC `testCashFlow` | — | adaptado: a grade larga de meses não cabe no iPhone; os mesmos valores aparecem mês a mês |
| Saldo inicial, entradas/saídas por categoria (com categoria pai e cor), totais, transferências (com conta filtrada), saldo do período e final | fin + financial | Seções do mês | idem | `FinCashFlowSection` | INT `testCashFlowAndExport` | — | implementado |
| Exportar XLSX | fin + financial | Botão Exportar → Quick Look/compartilhar | `GET /financial/cash-flow/export` | FS `exportCashFlow` | INT `testCashFlowAndExport` | — | implementado |

## Configurações do financeiro

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Contas: lista com tipo, banco/agência/conta, ativa, padrão, saldo e previsto, credenciamento | fin | Configurações › Contas | `GET /financial/accounts` | `FinAccountsView`, `FinAccountRow` | DEC | — | implementado |
| Adicionar/editar conta (tipo, nome, início, saldo inicial com sinal, banco, agência, conta, gerente, padrão, ativa) | fin + financial | Sheet | `POST/PUT /financial/accounts` | `FinAccountForm` | INT `testAccountsCategoriesAndCostCentersCrud` | — | implementado |
| Salvar e credenciar | fin + financial | Botão no formulário → credenciamento | idem + `charge-provider` | `FinAccountForm` + `FinChargeProviderView` | — | — | implementado |
| Excluir conta (não padrão) | fin + financial | Swipe/menu + confirmação | `DELETE /financial/accounts/{id}` | `FinAccountsView` | INT | — | implementado |
| Excluir contas em lote | fin + financial | Uma por vez (swipe) | idem | `FinAccountsView` | — | — | adaptado: o escritório tem poucas contas; a exclusão em lote não muda o resultado |
| Categorias: árvore de 1 nível, cor, sistema (cadeado), permite lançamento, situação | fin | Configurações › Categorias | `GET /financial/categories` | `FinCategoriesView` | DEC; INT | — | implementado |
| Adicionar/editar categoria (nome, cor, pai, permite lançamento, ativa; regras de padrão/sistema) | fin + financial | Sheet com `ColorPicker` | `POST/PUT /financial/categories` | `FinCategoryForm` | INT `testAccountsCategoriesAndCostCentersCrud` | — | implementado |
| Excluir categoria (exceto do sistema) | fin + financial | Swipe + confirmação | `DELETE /financial/categories/{id}` | `FinCategoriesView` | INT `testSystemCategoryCannotBeDeleted` | — | implementado |
| Excluir categorias em lote | fin + financial | Uma por vez (swipe) | idem | `FinCategoriesView` | — | — | adaptado: mesma ação por linha; não há diferença de resultado |
| Centros de custo: lista, adicionar/editar (nome, ativo), excluir | fin (+ financial para escrita) | Configurações › Centros de custo | `/financial/cost-centers` | `FinCostCentersView`, `FinCostCenterForm` | INT; UI `testCreateAndDeleteCostCenter` | — | implementado |
| Excluir centros em lote | fin + financial | Um por vez (swipe) | idem | `FinCostCentersView` | — | — | adaptado: mesma ação por linha |
| Faturamento: próxima fatura, retenções (nome, %, mínimo, até 10), Simples Nacional | adm + financial | Configurações › Faturamento | `GET/PUT /office/billing-settings` | `FinBillingSettingsView`, `FinBillingSettingsForm` | DEC `testBillingSettingsRoundTrip`; INT `testBillingSettingsRoundTripIsAdminOnly` | — | implementado |

## Credenciamento do provedor de cobrança (Asaas/Efí)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Situação do credenciamento (provedor, ambiente, chave mascarada, wallet, situação, datas, modo simulado) | fin (leitura) | Contas › conta › Credenciamento | `GET .../charge-provider` | `FinChargeProviderView` | DEC `testChargeSummaryProviderAndDetail`; INT `testNonAdminCannotCredentialProvider` | — | implementado |
| Assistente: provedor, ambiente (produção, sandbox/homologação, simulado), chave do Asaas ou Client_Id/Secret da Efí, validação de prefixo/espaços | adm | Seções 1 e 2 do formulário | — | `FinChargeProviderView` | — | — | implementado |
| Testar conexão | adm | Botão "Testar conexão" | `POST .../test` | FCS `testProvider` | INT `testNonAdminCannotCredentialProvider` (403) | — | implementado |
| Salvar credenciamento (com padrões); cadastro manual do webhook quando o automático falha | adm | Botão + sheet com URL/token para copiar | `POST .../connect` (`webhook.manualSetup`) | FCS `connectProvider`; `FinWebhookManualSheet` | INT `testChargesWithSimulatedProvider` | — | implementado |
| Padrões de cobrança (multa, juros, desconto, instruções, notificações, tarifas, dias após vencimento na Efí) | adm | Seção "Padrões de cobrança" | `PUT .../settings` | FCS `updateProviderSettings` | DEC `testChargeInputEncoding`; INT | — | implementado |
| Verificar webhook ("Já cadastrei — verificar") | adm | Botão | `POST .../webhook/verify` | FCS `verifyWebhook` | — | — | implementado |
| Trocar chave/credenciais; remover credenciamento | adm | Botões + confirmação | `PUT .../charge-provider`, `DELETE .../charge-provider` | FCS `connectProvider`, `disconnectProvider` | INT | — | implementado |
| Certificado .p12 da Efí: enviar, trocar, testar escopos, remover; validade e avisos | adm (leitura fin) | Seção do certificado com seletor de arquivos (`fileImporter`) | `GET/POST/DELETE /financial/efi/{id}/certificate`, `POST .../test` | FCS `uploadEfiCertificate`…; `FinEfiCertificateSection` | DEC `testCarnetContactsInvoiceAndEfi` | — | implementado |
| Saldo e extrato Pix da Efí (sincronizar, exportar CSV, comprovante PDF) — no web, em Relatórios | fin | Credenciamento › "Saldo e extrato da conta Efí" | `/financial/efi/{id}/balance`, `/statement`, `/statement/sync`, `/statement/export`, `/statement/{line}/receipt` | `FinEfiStatementView` | DEC | — | adaptado: no web fica em Relatórios (outro grupo); no iOS fica junto da conta Efí |

## Cobranças

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Sem conta credenciada: "Credencie uma conta para emitir cobranças" | fin | Estado vazio com "Credenciar conta" | `GET /financial/accounts` | `ChargesListView` | UI `testChargesOpensListOrCredentialingHint` | — | implementado |
| Seletor de conta (várias contas credenciadas) e selo de ambiente sem valor real | fin | `Picker` no topo | — | `ChargesListView.content` | — | — | implementado |
| Situação: recebidas, confirmadas, aguardando, vencidas (valor, quantidade, participação), por período | fin | Indicadores tocáveis (abrem a lista filtrada) | `GET /financial/charges/summary` | FCS `summary`; `summaryGrid` | DEC; INT `testChargesWithSimulatedProvider` | — | implementado |
| Exibição em gráfico | fin | Indicadores com participação (%) | idem | `summaryGrid` | — | — | adaptado: o gráfico de barras repete os mesmos quatro valores; no iPhone ficam os indicadores com a participação |
| Lista paginada (página) com rolagem infinita, busca, contagem e total | fin | Lista | `GET /financial/charges` (`page`, `pageSize`, `q`) | FCS `list`; `ChargesListView` | DEC `testChargesPageAsaasAndEfiCarnet`, `testChargeListQueryAndPeriods`; INT | — | implementado |
| Filtros: situação, forma de pagamento, vencimento (períodos), origem (Efí) | fin | Sheet "Filtros das cobranças" | `status`, `billingType`, `from`/`to`, `source` | `FinChargeFiltersSheet`, `FinChargePeriod` | DEC `testChargeListQueryAndPeriods` | — | fora do iOS: os filtros saíram do Financeiro a pedido do dono do produto (30/11/2026) |
| Ordenação por nome, valor, descrição, forma, vencimento, emissão, crescente/decrescente | fin | Menu "Mais" › Ordenar | `sort`, `dir` | `ChargesListView.toolbar` | DEC | — | implementado |
| Atualizar com o provedor (Asaas, `fresh`) / Sincronizar com a Efí (situação da última sincronização) | fin | Menu "Mais" e puxar para atualizar | `fresh=true`; `GET/POST /financial/charges/sync` | FCS `sync`, `syncStatus` | — | — | implementado |
| Linha: cliente, descrição, forma, situação, vencimento, emissão, carnê (pagas/total), NFS-e, origem, "Sem contato vinculado" | fin | `FinChargeRowView` | `ChargeRow` | `ChargesListView.swift` | DEC | — | implementado |
| Adicionar cobrança (cliente, forma conforme provedor, valor ≥ R$ 5, parcelas 1–12, vencimento, juros, multa %/fixa, desconto + prazo, descrição, Correios, imprimir depois) | fin | Sheet "Adicionar cobrança" | `POST /financial/charges` | FCS `create`; `FinChargeFormView` | DEC `testChargeInputEncoding`; INT `testChargesWithSimulatedProvider` | — | implementado |
| Aviso de CPF/CNPJ ausente do cliente | fin | Aviso no formulário com link para o contato | `GET /contacts/{id}`; 422 `CONTACT_MISSING_DOCUMENT` | `FinChargeFormView.checkDocument` | — | — | implementado |
| Cadastrar novo cliente pelo formulário da cobrança | fin | Abrir o contato existente | `POST /contacts` (grupo Contatos) | — | — | — | adaptado: o cadastro de contato é do grupo Contatos; no iOS o aviso leva ao contato para completar o CPF/CNPJ |
| Editar cobrança (Asaas; Efí só o vencimento) | fin | Detalhe › Editar, menu de contexto | `PUT /financial/charges/{id}` | FCS `update` | INT | — | implementado |
| Imprimir/baixar boleto (1 a 50; lotes acima disso) | fin | Detalhe, swipe, menu, lote → Quick Look ou folha de compartilhamento | `GET /financial/charges/boletos` | FCS `boletos`; `ChargesListView.boletos` | — | — | implementado |
| Remover cobrança / cancelar carnê (confirmação com o efeito no lançamento de origem) | fin | Swipe, menu, detalhe | `DELETE /financial/charges/{id}`, `POST .../bulk-delete` | FCS `remove`, `removeMany` | INT | — | implementado |
| Detalhe da Efí: cobrança/parcela (resumo, dados do cliente, histórico, itens, anotações) | fin | `ChargeDetailView` | `GET /financial/charges/{id}/detail` | FCS `detail` | DEC `testChargeSummaryProviderAndDetail` | — | implementado |
| Detalhe do carnê (parcelas com navegação, histórico, itens, links) | fin | `ChargeDetailView` do carnê → parcela | `GET /financial/charges/carnets/{id}` | FCS `carnet` | DEC `testCarnetContactsInvoiceAndEfi` | — | implementado |
| Marcar como pago (Efí), alterar vencimento, cancelar cobrança/parcela | fin | Ações do detalhe | `POST .../settle`, `.../due-date`, `DELETE` | FCS `settle`, `changeDueDate`, `remove` | — | — | implementado |
| Cancelar carnê, replicar carnê | fin | Ações do carnê e do menu | `POST /financial/charges/carnets/{id}/cancel`; formulário pré-preenchido | FCS `cancelCarnet`; `FinChargeTemplate` | — | — | implementado |
| Anotação (cobrança ou carnê) | fin | "Adicionar anotação" | `POST .../notes`, `.../carnets/{id}/notes` | FCS `addNote`, `addCarnetNote` | — | — | implementado |
| Enviar por e-mail (cobrança ou carnê) | fin | Sheet com o e-mail do cliente | `POST .../resend`, `.../carnets/{id}/resend` | FCS `resend`, `resendCarnet` | — | — | implementado |
| Visualizar boleto/link, baixar PDF, compartilhar por WhatsApp | fin | QR Code do link, copiar e `Link` para o Safari (compartilhar e WhatsApp saíram em 30/11/2026, decisão do dono do produto) | `invoiceUrl`, `bankSlipUrl`, `links` | `ChargeDetailView.paymentSection` | — | — | adaptado |
| Vincular a lançamento (cobrança emitida fora do Orvya) | fin | Sheet com lançamentos compatíveis | `POST /financial/charges/{id}/link-entry` | FCS `linkEntry`; `FinLinkEntrySheet` | — | — | implementado |
| Vincular ao cadastro de contatos (candidatos pelo CPF/CNPJ, duplicidade, cadastrar o pagador) | fin | Sheet "Vincular ao cadastro de contatos" | `GET/POST .../contact`, `POST .../contact/new` | FCS `contactCandidates`, `linkContact`, `createContactFromPayer`; `FinLinkContactSheet` | DEC | — | implementado |
| Mesclar contatos duplicados | fin | Aviso explica e pede a escolha do contato | `/contacts/merge` (grupo Contatos) | `FinLinkContactSheet` | — | — | adaptado: a mesclagem de contatos é tela do grupo Contatos; aqui se escolhe o contato da cobrança |
| Nota fiscal (Asaas): ver nota emitida/agendada, emitir (serviço municipal, descrição, valor, deduções, data, impostos, observações) | fin | Sheet "Nota fiscal" com busca de serviço municipal | `GET/POST /financial/charges/{id}/invoice`, `GET .../municipal-services` | FCS `invoice`, `issueInvoice`, `municipalServices`; `FinChargeInvoiceSheet` | DEC | — | implementado |
| Lote (Asaas): editar cobranças, emitir/consultar NFS-e — revisão uma a uma | fin | Modo seleção → sheets em sequência ("1 de N", pular, encerrar) | `PUT`, `invoice` | `ChargesListView.startReview` | — | — | implementado |
| Lote: alterar vencimentos, marcar como pagas (Efí), anotação (Efí), e-mail (Efí), replicar carnês, vincular a lançamentos, baixar boletos, remover | fin | Barra de ações do modo seleção (o compartilhar por WhatsApp saiu em 30/11/2026) | rotas acima, uma por cobrança; `bulk-delete` de 50 em 50 | `FinChargeActionSheet`, `ChargesListView` | — | — | implementado |
| Imprimir boletos em lote (aba do navegador) | fin | Baixar boletos → Quick Look (imprimir pelo compartilhar) | `GET /financial/charges/boletos` | `ChargesListView.boletos` | — | — | adaptado: no iOS a impressão sai do Quick Look/compartilhar (AirPrint) |
| Selecionar todos os resultados (carrega as páginas) | fin | "Selecionar todas" | `GET /financial/charges?pageSize=100` | FCS `listAll` | — | — | implementado |
| Exportar CSV das cobranças (em Relatórios no web) | fin | Menu "Mais" › Exportar CSV | `GET /financial/charges/export` | FCS `exportCSV` | INT `testChargesWithSimulatedProvider` | — | implementado |
| Aba Cobranças do contato | fin | Serviço pronto para o grupo Contatos | `GET /financial/charges/contacts/{contactId}` | FCS `byContact`; `ChargeDetailView(id: "<conta>|<id>")` | — | — | implementado (a aba é desenhada pelo grupo Contatos) |
| Emitir/consultar/cancelar cobrança de lançamento e fatura; simular pagamento (sandbox) | fin | Lançamento/fatura (emitir e ver); serviço para cancelar e simular | `POST/GET/DELETE .../charge`, `.../charge/simulate-payment` | FS `chargeEntry`, `entryCharge`, `cancelEntryCharge`, `simulateEntryPayment`, `chargeBill`… | INT `testChargesWithSimulatedProvider` | — | implementado |

## Honorários e despesas

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Resumo (lançado bruto, faturado/recebido líquido, a faturar líquido; reembolsado, a reembolsar; adiantado, utilizado, saldo) | hon + billing | Indicadores de cada aba | `GET /billing/summary` | FBS `summary`; `FinHonorariesContent` | DEC `testHonorariesExpensesAndSummary`; INT | — | implementado |
| Estado vazio "Aprimore sua gestão de honorários" | hon + billing | `ContentUnavailableView` com Adicionar honorário | idem | `FinHonorariesContent` | — | — | implementado |
| Abas Honorários / Despesas; segmentado Despesas / Adiantamentos | hon + billing | `Picker` segmentado | `kind` | `FinHonorariesContent`, `FinExpensesList` | — | — | implementado |
| Lista de honorários por cursor, busca, filtro de status, total | hon + billing | Lista com busca | `GET /honoraries` | FBS `honoraries`; `FinHonorariesList` | INT `testHonorariesSuccessAndExpensesWithAttachments` | — | adaptado: sem o filtro de status (saiu em 30/11/2026, decisão do dono do produto) |
| Linha: status, vencimento, descrição, % no êxito, processo/cliente, responsável, valor, recebido | hon + billing | `FinHonoraryRow` | `Honorary` | `HonorariesView.swift` | DEC | — | implementado |
| Menu Adicionar: Honorário, Honorário com % no êxito, Despesa | hon + billing | Botão `+` | — | `FinHonorariesContent` | — | — | implementado |
| Honorário: processo ou atendimento*, cliente*, responsável*, linhas (vencimento, valor, descrição, repetir mensalmente), adicionar N linhas (até 60) | hon + billing | Sheet com seções por linha e `Stepper` | `POST /honoraries` | `FinHonoraryFormView` | INT `testHonoraryBillLifecycle` | — | implementado |
| Honorário com % no êxito (percentual, alertar ao encerrar, descrição) | hon + billing | Sheet | `POST/PUT /honoraries` | `FinHonoraryFormView` | INT | — | implementado |
| Editar honorário (só a faturar/aguardando êxito) e excluir | hon + billing | Toque abre o formulário; swipe/menu excluir | `PUT/DELETE /honoraries/{id}` (409 `HONORARY_BILLED`) | FBS | INT | — | implementado |
| Excluir honorários em lote | hon + billing | Modo seleção | `DELETE` por linha | `FinHonorariesList.remove` | — | — | implementado |
| Lista de despesas/adiantamentos por cursor, busca, filtro de status, anexos | hon + billing | Lista | `GET /expenses` | FBS `expenses`; `FinExpensesList` | INT | — | adaptado: sem o filtro de status (saiu em 30/11/2026, decisão do dono do produto) |
| Despesa: tipo, vínculos, linhas (data, valor, descrição) com comprovantes por linha | hon + billing | Sheet com `AttachmentPicker` por linha | `POST /expenses` (JSON ou multipart `data` + `files.<linha>`) | FBS `createExpenses` | DEC `testExpenseMultipartUsesRowFieldNames`; INT | — | implementado |
| Editar despesa, anexar, baixar e remover anexo (409 `ATTACHMENTS_CHANGED`), resultado parcial quando o anexo falha | hon + billing | Sheet de edição com anexos existentes | `PUT /expenses/{id}`, `POST/GET/DELETE .../attachments` | FBS; `FinExpenseFormView` | INT `testHonorariesSuccessAndExpensesWithAttachments` | — | implementado |
| Excluir despesa/adiantamento | hon + billing | Swipe/menu + confirmação | `DELETE /expenses/{id}` (409 `EXPENSE_BILLED`) | FBS `deleteExpense` | INT | — | implementado |
| Excluir despesas em lote | hon + billing | Uma por vez (swipe) | idem | `FinExpensesList` | — | — | adaptado: mesma ação por linha; o lote de honorários cobre o caso de uso principal |

## Permissões e isolamento

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Colaborador e supervisionado sem financeiro recebem 403 | — | Item oculto no menu; `ErrorStateView` | 403 | `FinAccess` | INT `testProfilesWithoutFinancialAccessAreDenied`; UI `testCollaboratorDoesNotSeeFinancial` | — | implementado |
| Credenciamento e faturamento só para administrador | adm | Campos desabilitados e aviso | 403 | `FinChargeProviderView.canEdit`, `FinSettingsSection` | INT `testNonAdminCannotCredentialProvider`, `testBillingSettingsRoundTripIsAdminOnly` | — | implementado |
| Outro escritório não lê registros do Silva | — | — | 404 | — | INT `testOtherOfficeCannotReadSilvaRecords` | — | implementado |
