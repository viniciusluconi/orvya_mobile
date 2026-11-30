# Paridade iOS — Publicações, Monitor de buscas e Workflows

Grupo B (parte de publicações). Fontes conferidas: `frontend/apps/web/src/modules/{publications,lawsuitSearch,workflows}`,
`backend/app/Modules/{Publications,Monitors,SearchApi,Workflows}` e `backend/app/Core/Shared/Schemas/{Publications,Workflows}.php`.
Situação `implementado` = código pronto aguardando o CI (nenhuma linha está `verificado`).

Siglas dos arquivos:
- Dados: `PS` = `ios/OrvyaKit/Sources/OrvyaKit/Services/PublicationsService.swift`, `LS` = `.../LawsuitSearchService.swift`, `WS` = `.../WorkflowsService.swift` (modelos em `Models/Publications.swift`, `Models/LawsuitSearch.swift`, `Models/Workflows.swift`).
- Telas (`ios/Orvya/Features/Publications/`): `PL` = `PublicationsListView.swift`, `PD` = `PublicationDetailView.swift`, `PA` = `PublicationAssignSheet.swift`, `PAt` = `PublicationActivitySheet.swift`, `PI` = `PublicationImportSheet.swift`, `PC` = `PublicationSettingsView.swift`, `LM` = `LawsuitSearchView.swift`, `LD` = `LawsuitSearchDetailView.swift`, `LN` = `LawsuitNewSearchView.swift`, `WL` = `WorkflowsListView.swift`, `WE` = `WorkflowEditorView.swift`.
- Testes: `DT` = `ios/OrvyaKit/Tests/OrvyaKitTests/{Publications,LawsuitSearch,Workflows}DecodingTests.swift`, `IT` = `ios/OrvyaKit/Tests/OrvyaIntegrationTests/{Publications,LawsuitSearch,Workflows}IntegrationTests.swift`, `UT` = `ios/OrvyaUITests/PublicationsFlowTests.swift`.

## Publicações — lista (`/app/publications`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Abas Recebidas/Concluídas/Dispensadas com contadores | `publications.access` + plano `publications` | Aba Publicações (entre Processos e Notificações); seletor segmentado com a contagem | `GET /publications/counts` | `PS.counts`, `PL` | DT `testCountsNeighborsSuggestions`; IT `testCountsAndListsDecodeForEveryTabAndPeriod`; UT `testPublicationsListOpensDetailAndSettings` | IT confere total da lista = contador de cada aba | implementado |
| Filtro de período (7/30/90 dias, 12 meses, todo) | idem | Menu ⋯ › Período; faixa "Limpar" | `GET /publications?period=` | `PS.list`, `PL` | IT (todos os períodos) | — | implementado |
| Busca por conteúdo, diário ou CNJ (≥4 dígitos) | idem | `.searchable` com espera de 350 ms e Enter | `GET /publications?q=` | `PS.list`, `PL` | DT `testServiceSendsQueryAndTreatmentPaths`; IT (busca pelo sufixo); UT | — | implementado |
| Paginação por cursor | idem | Rolagem infinita, puxar para atualizar | `limit`/`cursor` → `{items,nextCursor,total}` | `PagedLoader`, `PL` | DT `testListPageDecodes` | — | implementado |
| Linha: data, diário, processo vinculado (ficha/CNJ/título) ou sugerido, selo da situação, trecho de 420 caracteres, atividades criadas, "Concluída/Dispensada por" | idem | `PublicationRow` | item de `GET /publications` | `PL` (`PublicationRow`), `PubText.excerpt` | DT `testListPageDecodes` | — | implementado |
| Escritório sem publicações: "Receba e trate…" com Configurar e Importar | idem | Estado vazio com os dois botões | `counts` zerados | `PL` | — | — | implementado |
| Vazios: "Tudo tratado por aqui!", "Nenhuma publicação concluída/dispensada", "Nenhuma publicação encontrada" | idem | `EmptyStateView` por aba e filtro | — | `PL` | — | — | implementado |
| Faixa "A captura automática é dos planos pagos" | plano sem `publicationNames` | `BannerView` no topo da lista | `me.plan.limits.publicationNames` | `PL` | — | — | implementado |
| Seleção múltipla e "selecionar todos os resultados" | não em Concluídas nem somente leitura | Selecionar › marcar linhas; "Selecionar todas (N)" percorre as páginas | `GET /publications?limit=100&cursor=` | `PL.selectAll` | — | — | implementado |
| Lote "Adicionar atividades" (fila de formulários) | Recebidas | Barra inferior › Atividades: um formulário por publicação, "Pular publicação" se falhar | `GET /publications/{id}` + `POST …/assign` | `PL`, `PA` (`PublicationBulkActivitiesFlow`) | — | — | implementado |
| Lote Concluir | Recebidas | Barra inferior › Concluir (5 por vez; falhas continuam selecionadas) | `POST /publications/{id}/complete` | `PL.runBulk` | IT `testLinkStandaloneActivityAssignAndComplete` | — | implementado |
| Lote Dispensar (confirmação) | Recebidas | Barra inferior › Dispensar + `confirmationDialog` | `POST …/discard` | `PL.runBulk` | IT `testImportedPublicationIsTreatedDiscardedRestoredAndExcluded` | — | implementado |
| Lote Restaurar | Dispensadas | Barra inferior › Restaurar | `POST …/restore` | `PL.runBulk` | IT (restaurar e 422 `PUBLICATION_NOT_REJECTED`) | — | implementado |
| Lote "Não é do escritório (excluir)" (confirmação forte) | Recebidas/Dispensadas | Barra inferior › Excluir + confirmação destrutiva | `POST …/exclude` | `PL.runBulk` | IT (404 depois de excluir) | — | implementado |
| Ações por linha (adaptação do toque/menus) | não somente leitura | Deslizar: Concluir/Restaurar (esquerda), Dispensar/Não é do escritório (direita); menu de contexto com copiar número | mesmos endpoints | `PL` | — | — | adaptado (o web só trata em lote ou na página; no iPhone a linha ganhou gestos com as mesmas regras e confirmações) |
| Abrir a publicação com a aba, a busca e o período da lista | idem | Toque na linha (`PublicationListContext`) | `GET /publications/{id}` | `PL` → `PD` | UT | — | implementado |
| "Analisar com IA" / "Ver análise da IA" na linha | `features.aiAnalysis` | — | módulo AiAnalysis | — | — | inventário D (IA) | fora do iOS (pertence ao módulo AiAnalysis, grupo D; este grupo não implementa a IA) |
| Sem acesso: Colaborador ou plano sem `publications` | — | `PubLockedView` (e o item some da aba Menu) | `403 FORBIDDEN`/`FEATURE_DISABLED` | `PL`, `PD`, `MoreView` | IT `testCollaboratorHasNoAccessToPublications` | — | implementado |

## Publicações — página (`/app/publications/:id`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Cabeçalho: data, diário, selo, número com copiar, processo vinculado (link) | idem | Primeira seção; link abre o processo (`AppRoute.matter`) | `GET /publications/{id}` | `PS.detail`, `PD` | DT `testDetailWithSearchAndActivities`; IT | — | implementado |
| Dados: disponibilizada/data, diário, origem, pesquisa (nome · OAB), recebida em, concluída/dispensada por | idem | `InfoRow` no cartão do texto | idem (`search`, `createdAt`) | `PD.textSection` | DT | — | implementado |
| Texto completo com destaques de prazos e datas e do termo pesquisado; alternar destaques; copiar | idem | Texto selecionável com fundo nos trechos; "Destacar prazos e datas"; copiar (o compartilhar saiu em 30/11/2026) | conteúdo em texto (HTML convertido) | `PubText.plain/highlighted`, `PD` | — | mesmas expressões de `publicationText.ts` | implementado |
| Anterior/próxima na lista de origem e posição "N de M" | idem | Setas na barra; rodapé com a posição | `GET /publications/{id}/neighbors` | `PS.neighbors`, `PD` | IT (posição 1 de 2, próxima) | — | implementado |
| Processo: vincular ao sugerido pelo CNJ, escolher outro, trocar (sem concluir) | não concluída, não somente leitura | Seção Processo com `EntityPicker` de processos | `POST /publications/{id}/link` | `PS.link`, `PD` | IT (vínculo e 422 com processo inexistente) | — | implementado |
| "Cadastrar processo" com o CNJ preenchido | idem | Aviso "Nenhum processo cadastrado com o número…" | `/app/matters/new?cnj=` | `PD` | — | `AppRoute` não tem rota de cadastro de processo | adaptado (o cadastro de processo é do módulo Processos; a base não oferece rota de criação compartilhada) |
| Sugestões de atividades pelo texto | Recebidas | Lista na seção Atividades | `GET /publications/{id}/suggestions` | `PS.suggestions`, `PD` | DT; IT (prazo sugerido) | — | implementado |
| "Revisar e criar atividades" e concluir (tipo, título, data/hora, responsável, workflow) | Recebidas; Colaborador sem prazo/audiência; workflow com plano `workflows` | Folha "Criar atividades e concluir" | `POST /publications/{id}/assign` + `GET /workflows` + `GET /lookups/members` | `PS.assign`, `PA` | DT `testAssignAndSearchBodiesEncodeLikeTheWeb`; IT (prazo criado, 422 sem data e com workflow inexistente, 409 depois) | — | implementado |
| "+" atividade avulsa ligada à publicação sem concluir, com o título da tabela do tipo (escolher ou cadastrar item) | não Dispensada, não somente leitura | Menu "+" da seção › Prazo/Audiência/Tarefa/Evento; "Título" abre a tabela (`ActivityTitlePicker` do grupo Atividades) | `POST /activities` (`sourcePublicationId`, `titleItemId`), `GET /activity-title-items/{type}`, `GET /task-lists` | `PS.createActivity/titleItems/taskLists`, `PAt` | IT (criada, contada e removida) | — | implementado |
| Atividades já criadas (abrir; riscadas se concluídas/canceladas) e "Mais N que você não tem acesso" | idem | Linhas com link para a atividade (`AppRoute.activity`) | `activities`, `activitiesCount` | `PD` | DT | — | implementado |
| Concluir (confirma se há prazo/audiência sem atividade) | Recebidas | Botão Concluir + "Concluir sem criar atividades?" | `POST …/complete` | `PS.complete`, `PD` | IT (concluir sem processo; 409 repetido) | — | implementado |
| Dispensar (confirmação), Restaurar, "Não é do escritório" (confirmação) | não somente leitura | Botões no fim da página; após excluir vai para a próxima ou volta | `POST …/discard\|restore\|exclude` | `PD.act` | IT; UT `testImportedPublicationIsDiscardedRestoredAndExcluded` | — | implementado |
| Faixa após tratar com "Ir para a próxima"/"Voltar para a lista" | — | Seção de confirmação | `neighbors.nextId` | `PD` | — | — | implementado |
| "Ver no processo" (concluída) | — | Link para a aba Andamentos do processo | `AppRoute.matter(tab: "events")` | `PD` | — | — | implementado |
| Análise com IA, "Minuta de resposta", "Pesquisar jurisprudência" | `features.aiAnalysis` | — | módulo AiAnalysis | — | — | inventário D (IA) | fora do iOS (módulo AiAnalysis, grupo D) |
| Publicação inexistente ou excluída do app | — | "Publicação não encontrada" | `404` | `PD` | IT `testOtherOfficeCannotReachSilvaPublications` | — | implementado |

## Publicações — importação manual

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Arquivo `.csv`/`.json` | não somente leitura | Menu ⋯ › Importar › Arquivo (Arquivos do iOS) | `POST /publications/import` `{csv}` ou `{items}` | `PS.importPublications`, `PI` | DT `testImportPayloadParsingAndLineErrors` | — | implementado |
| Colar conteúdo (CSV ou JSON) | idem | Importar › Colar conteúdo | idem | `PI` | IT `testCsvImportReportsRejectedLinesAndJsonValidation`; UT | — | implementado |
| Exemplo de CSV | — | "Ver exemplo de CSV" | — | `PI` | — | — | implementado |
| Linhas recusadas com "Reimportar somente rejeitadas" | — | Lista "Linhas não importadas"; o campo recebe as rejeitadas em JSON | `{imported,rejected,errors,rejectedItems}` | `PI` | IT (linha 2 recusada) | — | implementado |
| Lista JSON inválida: erros por item | — | Mesma lista, a partir de `items.<i>.<campo>` | `422 VALIDATION_ERROR` | `PublicationImportPayload.lineErrors` | DT; IT | — | implementado |
| CSV sem nenhuma linha válida: erros por linha de `details.errors` | — | Mostra a mensagem do servidor | `422 IMPORT_INVALID` | `PI` | — | `APIError` da base só expõe `fieldErrors` | adaptado (o envelope de erro da base não guarda `details.errors`; as linhas aparecem quando ao menos uma é importada) |

## Publicações — configurações (`/app/publications/settings`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lista de nomes: tipo de pessoa, homônimos, OAB, abrangência, quem recebe, situação (inativa, ativa a partir de, falha, ativa) | `publications.access` | Menu ⋯ › Configurar publicações | `GET /publication-searches` | `PS.searches`, `PC` | DT `testSearchListAndSituation`; IT; UT | — | implementado |
| "N de M nomes do plano em uso", limite zero, sem captura automática, falhas de captura | idem | Faixas no topo | `limit`, `used`, `provider`, `lastError` | `PC` | DT | — | implementado |
| Cadastrar nome (PF/PJ, nome, homônimos, OAB/UF, CPF, abrangência, estados, quem recebe) | não somente leitura; limite do plano | Folha "Adicionar pesquisa" | `POST /publication-searches` | `PS.createSearch`, `PC` (`PublicationSearchFormSheet`) | IT `testPublicationSearchesCrudAndValidation` | — | implementado |
| Editar | idem | Toque na linha ou menu de contexto | `PUT /publication-searches/{id}` | `PS.updateSearch`, `PC` | IT | — | implementado |
| Excluir (confirmação) e excluir em lote | idem | Deslizar/menu; Selecionar › Excluir pesquisas | `DELETE /publication-searches/{id}` | `PS.deleteSearch`, `PC` | IT (204 e 404 repetido) | — | implementado |
| Limite de nomes atingido | plano | "Cadastrar nome" desabilitado; `402` vira aviso | `402 PLAN_LIMIT_REACHED` | `PC` | — | — | implementado |
| Botão "Conhecer planos" | — | — | `/app/plan` | — | — | CONVENCOES (App Review 3.1.1) | fora do iOS (o app não vende planos) |

## Monitor de buscas (`/app/lawsuit-search/results`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Abas Consulta processual, Consulta por advogado, Em monitoramento | plano `lawsuitSearch` | Menu › Monitor de buscas; seletor segmentado | `GET /lawsuit-monitors?mode=INDIVIDUAL\|BATCH\|LINKS` | `LS.list`, `LM` | DT `testListItemsPendingPausedAndLinks`; IT `testQuotaListsAndDetailsDecode`; UT | — | implementado |
| Filtro de situação (em andamento, pausadas, com resultados, importadas, sem resultados, com falha) | idem | Seletor "Situação" | `status=` | `LS.list`, `LM` | IT (`status=NOT_FOUND`, `PAUSED`) | — | implementado |
| Busca por CNJ ou OAB (até 40) | idem | `.searchable` | `q=` | `LS.list`, `LM` | DT; IT | — | implementado |
| Linha: data, busca, tipo/processo, fonte, situação, resultados; paginação | idem | `LawsuitSearchRow`, rolagem infinita | `{items,nextCursor,total}` | `LM` | DT | — | implementado |
| Atualização a cada 2,5 s enquanto pendente e aviso quando termina | idem | `.task` com espera; toast de conclusão/falha | mesma lista | `LM.track` | — | — | implementado |
| Tentar novamente (linha e lote) | `records.create`; criador ou coordenador | Deslizar/menu; Selecionar › Ações | `POST /lawsuit-monitors/{id}/retry` | `LS.retry`, `LM` | IT (409 `SEARCH_ALREADY_FINISHED`, 403 colaborador) | — | implementado |
| Pausar e retomar (linha, lote e detalhe) | idem | Deslizar/menu/Ações/menu do detalhe | `POST …/pause`, `POST …/resume` | `LS.pause/resume`, `LM`, `LD` | IT `testCnjSearchIsIdempotentPausableAndRemovable` | — | implementado |
| Remover (confirmação) | criador ou coordenador; vínculos não | Deslizar/menu/Ações/menu do detalhe | `DELETE /lawsuit-monitors/{id}` | `LS.remove`, `LM`, `LD` | IT (204, 404, 422 `MONITORING_SEPARATE`, 403) | — | implementado |
| Detalhe do vínculo: situação, última coleta, próxima tentativa, sincronizar de novo, processos vinculados | — | `LD.linkSections` | `GET /lawsuit-monitors/monitoring:{id}` | `LS.detail`, `LD` | DT `testCreateSendsIdempotencyKeyAndListQuery` | — | implementado |
| Detalhe da busca pausada | — | Faixa, contagem, resultados e Retomar | idem | `LD.pausedSections` | DT | — | implementado |
| Detalhe da importação automática (pendentes, "Tentar adicionar pendentes", "Retomar busca") | — | `LD.autoImportSections` | `POST …/retry-auto-import` | `LS.retryAutoImport`, `LD` | DT `testAutoImportStatusAndRerunNotice` | — | implementado |
| Detalhe da busca: em andamento, falha com nova tentativa, sem resultado, resultados com classe, juízo, distribuição e fonte (dados parciais, DataJud provisório) | — | `LD.searchSections` | `GET /lawsuit-monitors/{id}?cursor=&limit=30` | `LS.detail`, `LD` | DT `testDetailOfOabSearch`; IT | — | implementado |
| Importar um processo (monitorar opcional; CNJ já monitora) | `records.create` | Botão "Importar processo" na linha | `POST …/import` | `LS.importResult`, `LD` | IT (422 `MONITOR_RESULT_NOT_FOUND`, 409 `SEARCH_PAUSED`, 404 outro escritório) | — | implementado |
| Importar selecionados em lote (todos com exceções) e acompanhamento do job | idem | "Selecionar para importar em lote", "Selecionar todos", confirmação e progresso | `POST …/import-batch`, `GET /jobs/{id}` | `LS.importBatch/job`, `LD` | DT `testQuotaCreateImportAndJob`; IT (422 `MONITOR_NOTHING_TO_IMPORT`, 404 de job) | — | implementado |
| Paginação dos resultados (30 por página) | — | "Carregar mais" | `resultNextCursor` | `LD.loadMore` | IT (índices em ordem) | — | implementado |
| Aviso da releitura semanal da OAB interrompida | — | `BannerView` no detalhe | `errorCode=OAB_RERUN_FAILED` | `LD` | DT | — | implementado |
| Abrir o processo importado/vinculado | — | "Ver processo importado"/"Abrir processo" | `AppRoute.matter` | `LD`, `LM` | — | — | implementado |
| Ponto colorido do Monitor no menu lateral (`useSearchActivity`) | — | — | `GET /lawsuit-monitors?limit=30` | — | — | o menu Mais é da base compartilhada | fora do iOS (indicador do menu lateral do web; o iPhone não tem menu lateral e o menu Mais pertence à base) |
| Links de aviso `/app/lawsuit-search/results?…` | — | Abre o Monitor | rota da web | `RouteDestination` (`"lawsuit-search"`) | — | alteração mínima na base | implementado |

## Nova busca (`/app/lawsuit-search/new`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Pelo número CNJ (até 40, um por linha ou separados por vírgula; contagem e inválidos) | plano + `records.create` + não somente leitura | Monitor › "+" › Número CNJ | `POST /lawsuit-monitors` `{mode:CNJ,cnjNumbers}` | `LS.create`, `LawsuitSearchCNJ`, `LN` | DT `testCnjRulesAndCreateBodies`; IT (422 inválido, vazio e 41 números) | — | implementado |
| Pela OAB (inscrição, UF, tribunais opcionais) e aviso de modalidade desativada | idem | "+" › OAB; "Adicionar tribunal" (busca de tribunais) | `{mode:OAB_BATCH,oabNumber,oabUf,courtIds}`, `/suggest?type=court` | `LN` | DT; IT (422 OAB inválida) | — | implementado |
| Por tribunal ou fonte: grupo, instância/sistema, avisos ("Como esta fonte funciona") e campos dinâmicos `cnj`/`text`/`select` | idem | "+" › Tribunal ou fonte | `GET /lawsuit-monitors/catalog`, `{mode:MODALITY,modalityId,parameters}` | `LS.catalog`, `SearchCatalog.sourceGroups`, `LN` | DT `testCatalogGroupsAndFieldValidation`; IT `testCatalogDecodesWhenTheSearchEngineAnswers` | — | implementado |
| Formulários preservam o digitado ao trocar de tipo | — | Estados separados por tipo (e por modalidade) | — | `LN` | — | — | implementado |
| Chave de idempotência por intenção | — | `ActionRunner` (mesma chave até o sucesso) | cabeçalho `Idempotency-Key` | `LS.create`, `LN` | DT; IT (mesma busca na repetição, 409 `REQUEST_RESOURCE_REMOVED`) | — | implementado |
| Depois de aceitar, leva à aba certa do Monitor | — | Volta ao Monitor na aba do tipo criado | `items[0].mode` | `LN` → `LM` | DT (`resultsGroup`) | — | implementado |
| Vagas de monitoramento (atualiza a cada 30 s; demonstração) | — | Seção "Vagas de monitoramento" | `GET /lawsuit-monitors/quota` | `LS.quota`, `LN` | DT; IT | — | implementado |
| "Ampliar vagas no plano" | — | — | `/app/plan` | — | — | CONVENCOES (App Review 3.1.1) | fora do iOS (o app não vende planos nem vagas) |
| Sem plano, somente leitura ou sem `records.create` | — | `PubLockedView` com a mensagem do web | `403 FEATURE_DISABLED` | `LN`, `LM` | — | — | implementado |
| Boas-vindas da OAB (`/lawsuit-monitors/welcome-oab`) | — | — | `GET/POST/DELETE …/welcome-oab` | — | — | inventário A (lembrete no menu, grupo Conta) | fora do iOS (pertence ao grupo Conta e plano) |

## Workflows (`/app/workflows`)

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lista com título, descrição e número de atividades | plano `workflows` (qualquer perfil) | Menu › Fluxos de trabalho | `GET /workflows` | `WS.list`, `WL` | DT `testListAndGetDecode`; IT `testNonAdminReadsButCannotWrite` | — | implementado |
| Vazio para administrador e para os demais | — | `ContentUnavailableView` com "Criar workflow" (admin) | — | `WL` | — | — | implementado |
| Criar workflow | `admin.access`, não somente leitura | "+" › editor em folha | `POST /workflows` | `WS.create`, `WE` | IT `testCreateReadUpdatePreviewAndDelete`; UT `testWorkflowIsCreatedWithAStepAndDeleted` | — | implementado |
| Editar workflow | idem | Toque na linha › editor | `GET /workflows/{id}`, `PUT /workflows/{id}` | `WS.get/update`, `WE` | IT | — | implementado |
| Etapa: título, somar/subtrair N dias úteis/corridos à data da atividade/criação, prioridade, responsável (criador, da atividade, pessoa específica), "Criar outra" | idem | Folha da etapa | `steps[]` | `WorkflowStepEditorSheet` | DT `testInputEncodingAndValidation`; IT (422 `steps.0.responsibleUserId`) | — | implementado |
| Reordenar etapas (arrastar) | idem | "Reordenar" › alças de arrasto | ordem de `steps[]` | `WE` (`onMove`) | IT (nova ordem salva) | — | implementado |
| Remover etapa | idem | Deslizar na etapa | — | `WE` (`onDelete`) | — | — | implementado |
| Simular datas a partir da data da atividade | idem | Seção "Simular datas"; data ao lado de cada etapa | `POST /workflows/preview` | `WS.previewDraft`, `WE` | DT `testPreviewDraftBody`; IT (10 dias corridos) | — | implementado |
| Excluir (confirmação) e excluir em lote | idem | Deslizar/menu; Selecionar › Excluir workflows | `DELETE /workflows/{id}` | `WS.delete`, `WL` | IT (204, 404, 403 não admin, 404 outro escritório); UT | — | implementado |
| Quem não administra vê a lista sem ações | — | Linhas sem toque, sem gestos | `403` nas escritas | `WL` | IT | — | implementado |
| Datas do workflow salvo | — | (o web não usa) | `POST /workflows/{id}/preview` | `WS.preview` | DT; IT | — | implementado (camada de dados; sem tela no web) |
| Aplicar workflow na conclusão da publicação | plano `workflows` | Seletor "Aplicar workflow" no formulário de conclusão | `assign.workflowId` | `PA` | IT (422 workflow inexistente) | — | implementado |
