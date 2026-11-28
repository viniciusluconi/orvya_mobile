# Inventário D — Financeiro, Cobranças, Cálculos, IA e Configurações do escritório

Levantado do código em 28/11/2026 (commit `e47eade`). Frontend: `frontend/apps/web/src/modules/{financial,billing,charges,calculations,aiAnalysis,admin}`.
Backend: `backend/app/Modules/{Financial,Billing,Asaas,Efi,Charges,Calculations,Rgps,AiAnalysis,Office,Tenants}` e
`backend/app/Core/Shared/Schemas/Office.php`. Rotas do Super Admin aparecem só como referência (fora do app iOS).
Onde o código não deixa claro, está marcado **a confirmar**.

## 0. Convenções comuns (valem para todo este documento)

| Tema | Regra no código |
| --- | --- |
| Prefixo | Todas as rotas abaixo ficam sob `/api/v1` (`bootstrap/app.php`, `apiPrefix: 'api/v1'`). |
| Status de sucesso | POST sem `#[HttpCode]` responde **201**; os marcados respondem 200/202/204 (indicado nas tabelas). |
| Erro | `{"error": {"code", "message", "details"?, "requestId"}}`. Validação: 422 `VALIDATION_ERROR` com `details.fieldErrors: [{path, message}]` (path com ponto, ex. `fine.value`). Regra: 422 com código próprio. Conflito: 409. Limite do plano: 402 `PLAN_LIMIT_REACHED` (`details.limit/used/max/remaining`). 429 `RATE_LIMITED`. 502 `UPSTREAM_ERROR`. |
| Bloqueios globais | 403 `FORBIDDEN` (sem permissão), 403 `FEATURE_DISABLED` ("Esta função não está incluída no plano do escritório."), 403 `NO_TENANT`, 403 `TENANT_READ_ONLY` (escritório suspenso/cancelado/avaliação vencida, em qualquer escrita), 403 `TENANT_BLOCKED` (idem, para não administrador, em qualquer rota), 403 `IMPERSONATION_READ_ONLY`. |
| Dinheiro | **String decimal com ponto, nunca centavos inteiros.** Campos de registro (`value` do lançamento, honorário, despesa) saem normalizados sem zeros à direita (`"123.5"`, `"100"`, cast `DecimalValue`). Totais calculados saem com 2 casas (`"123.50"`, `Money::fromCents`). Cobranças: 2 casas (`fix2`). Na entrada aceita string ou número; string precisa casar `^\d{1,12}(\.\d{1,2})?$` (máx. 12 dígitos inteiros). Créditos de IA são **inteiros**. |
| Datas | Campos só-data (vencimento, baixa, emissão) saem como `"YYYY-MM-DDT00:00:00.000Z"` (ex. teste `FinancialBillsTest`: `"{$today}T00:00:00.000Z"`); timestamps em ISO UTC com milissegundos. Na entrada, data é `"YYYY-MM-DD"`. Datas de cobrança (`dueDate` de `ChargeRow`) vêm do provedor, em `"YYYY-MM-DD"`. |
| Paginação | Três estilos: **cursor** (`limit` + `cursor` → `{items, nextCursor, total}`; lançamentos, honorários, despesas), **página** (`page`/`pageSize` → `{items, total, page, pageSize}`; cobranças, extrato Efí) e **offset** (`offset`/`limit` → `{items, total, offset, limit}`; cálculos). |
| Listas na query | Filtros "CSV" aceitam `a,b,c` ou repetição do parâmetro. |
| Papéis (`Permissions::can`) | `financial.access` = flag `canAccessFinancial` do vínculo (ser administrador **não** dá acesso ao financeiro). `honoraries.access` = `canAccessHonoraries` **ou** `canAccessFinancial`. `admin.access` e `plan.manage` = `isAdmin`. Perfis: `COLLABORATOR`, `SUPERVISED_LAWYER`, `AUTONOMOUS_LAWYER`, `COORDINATOR`. |
| Funções do plano | `features` do `/auth/me` (`financial`, `billing`, `calculations`, `rgpsCalculations`, `aiAnalysis`, `aiAnalysisSetup`, `aiCredits`, `customerPortal`, `documents`, `reports`…). Ausência = incluída (`FeatureAccess::forPlan`). |

Menu da SPA (`layouts/AppShell.tsx`): **Financeiro** aparece com `financial.access` ou (`honoraries.access` e plano `billing`);
**Cobranças** com `financial.access`; **Cálculos** com plano `calculations`; **Configurações** com `admin.access`.

---

## 1. Financeiro (`/app/financial/...`)

### 1.1 Telas

| Rota SPA | Tela | Mostra | Condição |
| --- | --- | --- | --- |
| `/app/financial` | redireciona para `entries` | — | — |
| `/app/financial/entries` | Lançamentos | Saldo atual e previsto das contas ativas, KPIs do período (recebido/pago, a receber, a pagar, vencidas com contagem), tabela (vencimento, descrição com ícone de transferência/recorrência, fatura nº, documento, centro de custo, contato, conta quando há mais de uma, categoria, valor, situação). Clique abre o painel do lançamento (`?entry=<id>`). | `financial.access` (aba não exige plano `financial`) |
| `/app/financial/bills` | Faturas | Bloco "A faturar" por cliente (honorários + despesas), emissão de fatura com prévia de retenções, lista de faturas do mês com totais (bruto, líquido, pago) e detalhe. | `financial.access` + plano `financial` |
| `/app/financial/honoraries[/expenses]` | Honorários / Despesas (mesmo componente do antigo `/app/billing`) | Resumo (`/billing/summary`), abas Honorários e Despesas (segmentado Despesas/Adiantamentos). | `honoraries.access` + plano `billing` |
| `/app/financial/cash-flow` | Fluxo de caixa | Grade anual por categoria (entradas/saídas), saldo inicial, transferências (só com conta filtrada), saldo do período e final; janela de 5 meses (passado = realizado, atual = realizado e previsto, futuro = previsto). | `financial.access` + plano `financial` |
| `/app/financial/settings?section=accounts\|categories\|cost-centers\|billing` | Configurações | Contas (saldo, previsto, badge de credenciamento), categorias (árvore de 1 nível, uso), centros de custo, Faturamento (só administrador). | `financial.access`; escrita exige plano `financial` |
| `/app/financial/accounts/:id/charge-provider` (alias `/asaas`) | Credenciamento do provedor de cobrança | Provedor (Asaas/Efí), ambiente, chave mascarada, status do webhook, padrões de cobrança, certificado Efí. | `financial.access`; editar exige `admin.access` |
| `/app/billing`, `/app/billing/:tab` | redireciona para `/app/financial/honoraries` | — | — |

### 1.2 Ações e validações

| Onde | Ação | Chamada | Validação / regra |
| --- | --- | --- | --- |
| Cabeçalho Lançamentos | Menu Adicionar: Honorário (se plano `billing`), Outras Entradas, Saída, Transferência | criação (abaixo) | — |
| Filtros (botão único, etiquetas removíveis; estado na URL) | mês (`month=AAAA-MM` → `from`/`to`), busca `q`, conta, categoria (inclui filhas), centro de custo, tipo (IN/OUT), situação (`pending`/`overdue`/`settled`) | `GET /financial/entries` | busca em descrição, nº do documento e nome do contato |
| Formulário de lançamento | campos: tipo (`kind`), situação (realizado), vencimento, data da baixa, contato\*, descrição\* (≤500), valor\* (>0), nº documento (≤60), categoria\*, centro de custo, conta\*, processo/caso, "Repetir mensalmente" (cria 12 ocorrências) | `POST /financial/entries` / `PUT /financial/entries/{id}` | categoria ativa que aceite lançamento; conta e centro ativos. Na edição de série: `scope=this\|following`. |
| Formulário | "Salvar e emitir boleto" | salva e depois `POST /financial/entries/{id}/charge` `{billingType:'UNDEFINED'}` | só entrada (IN), não baixada, conta credenciada, contato com CPF/CNPJ |
| Linha / painel | Registrar baixa (data + conta), Desfazer baixa, Excluir (`scope`) | `settle`, `unsettle`, `DELETE ?scope=` | não vale para transferência, lançamento de fatura ou com cobrança ativa |
| Lote (seleção com "selecionar todos do filtro", carrega até o fim pelo cursor com `limit=100`) | Registrar baixas (pergunta data/conta uma vez), Desfazer baixas, Excluir lançamentos (transferência apaga os dois lados) | uma chamada por linha | escondido quando `readOnly` |
| Anexos do lançamento | enviar (até 20 arquivos, 25 MB cada), baixar, excluir (individual e em lote) | `POST .../attachments` multipart `files`, `GET .../attachments/{index}`, `DELETE .../attachments/{attachmentId}` | conta no armazenamento do plano |
| Transferência | origem\*, destino\* (≠ origem), data\*, valor\*, nº doc, descrição\*, responsável\* | `POST /financial/transfers` | gera 2 lançamentos realizados (OUT e IN); não editável, só excluível |
| Faturas › A faturar | busca por cliente, abrir cliente, escolher honorários/despesas, vencimento\*, observações (≤2000) | `GET /financial/to-bill`, `GET /financial/to-bill/{clientId}`, `POST /financial/bills/preview`, `POST /financial/bills` | ao menos 1 item |
| Faturas › lista | filtros mês e situação; lote: Baixar agrupadas/separadas (PDF), Marcar como pagas (data/conta), Desfazer pagamentos, Cancelar | `GET /financial/bills`, `.../pdf?layout=`, `mark-paid`, `reopen`, `cancel` | ver erros |
| Detalhe da fatura | marcar paga, reabrir, cancelar, emitir boleto/Pix, abrir PDF | `POST /financial/bills/{id}/{mark-paid\|reopen\|cancel}`, `POST /financial/bills/{id}/charge` | — |
| Fluxo de caixa | ano (‹ ›), conta, centro de custo, rolagem da janela de meses | `GET /financial/cash-flow` | exportação XLSX está em Relatórios (`/financial/cash-flow/export`) |
| Configurações › Contas | criar/editar (nome\* ≤120, tipo CHECKING/OTHER, padrão, ativa, início, saldo inicial com sinal, banco/agência/conta/gerente só em CHECKING), excluir (lote), "Salvar e credenciar" | `POST/PUT/DELETE /financial/accounts` | ver erros de conta |
| Configurações › Categorias | criar/editar (nome\*, cor `#RRGGBB`, pai, aceita lançamentos, situação), excluir (lote, exceto do sistema) | `/financial/categories` | 1 nível de subcategoria |
| Configurações › Centros de custo | criar/editar (nome\*, situação), excluir (lote) | `/financial/cost-centers` | — |
| Configurações › Faturamento (admin) | próximo nº de fatura\*, tipo de serviço, observações (≤2000), retenções (até 10: nome, %, retenção mínima), Simples Nacional | `GET/PUT /office/billing-settings` | `admin.access` + plano `financial` |
| Honorários | criar (Honorário: até 60 linhas com vencimento, valor, descrição, mensal ×12; % no êxito: percentual, descrição, alerta ao encerrar), editar, excluir (só `TO_BILL`/`PENDING_SUCCESS`) | `/honoraries` | processo **ou** atendimento obrigatório; cliente e responsável obrigatórios |
| Despesas | criar (até 60 linhas: data, valor, descrição, com anexos por linha), editar, excluir (só `TO_REIMBURSE`/`ADVANCED`), anexos | `/expenses` | idem |

### 1.3 Contrato HTTP — Financeiro

Todas com `financial.access` (classe). "Plano" = exige função `financial` do plano.

| Método e caminho | Plano | Entrada | Resposta |
| --- | --- | --- | --- |
| `GET /financial/accounts` | — | — | `Account[]`: campos do modelo + `manager {id,name}\|null`, `balance`, `pendingIn`, `pendingOut`, `forecastBalance` (strings 2 casas), `chargeProvider`, `chargeEnabled`, `chargeStatus`, `chargeEnvironment`, `chargeKeyLast4` |
| `GET /financial/accounts/{id}` | — | — | `Account` (404 "Conta não encontrada.") |
| `POST /financial/accounts` / `PUT …/{id}` | sim | `name`\* (1–120), `kind` (`CHECKING`\|`OTHER`, padrão CHECKING), `isDefault`, `isActive`, `startDate` (data\|""\|null), `openingBalance` (com sinal, padrão "0"), `bankCode` (≤60), `agency` (≤20), `accountNumber` (≤30), `managerContactId` | `Account`. 422 `ACCOUNT_DEFAULT_REQUIRED`, `ACCOUNT_DEFAULT_INACTIVE`, campo `managerContactId` |
| `DELETE /financial/accounts/{id}` | sim | — | 204. 409 `ACCOUNT_HAS_ENTRIES`, 422 `ACCOUNT_DEFAULT` |
| `GET /financial/categories` | — | — | `{count, items: Category[]}` raízes com `children[]`; cada uma com `entriesCount`, `isSystem`, `defaultFor`, `status` |
| `POST/PUT /financial/categories[/{id}]` | sim | `name`\* (≤120), `color` (`#RRGGBB`, padrão `#626E85`), `parentId`, `allowsEntries` (padrão true), `status` (`ACTIVE`\|`INACTIVE`) | categoria. 422 `CATEGORY_DEFAULT`, campo `parentId` |
| `DELETE /financial/categories/{id}` | sim | — | 204. 422 `CATEGORY_SYSTEM`; 409 `CATEGORY_HAS_CHILDREN`, `CATEGORY_IN_USE` |
| `GET /financial/cost-centers` | — | — | `[{id,name,status,entriesCount}]` |
| `POST/PUT/DELETE /financial/cost-centers[/{id}]` | sim | `name`\* (≤120), `status` | 409 `COST_CENTER_IN_USE` na exclusão |
| `GET /financial/entries` | — | `limit` (1–500, padrão 100), `cursor`, `q`, `from`, `to`, `accountId`, `categoryId`, `costCenterId` (CSV), `direction` (`IN`\|`OUT`), `status` (`settled`\|`pending`\|`overdue`), `counterpartId`, `matterId` | `{items: Entry[], nextCursor, total, totals:{in,out,balance,inSettled,outSettled,settledBalance,inPending,outPending,settledCount,inPendingCount,outPendingCount}}`. Ordem: vencimento, criação. Totais sem transferências, salvo filtro por conta. |
| `GET /financial/entries/summary` | — | mesma query | `{groups:{settled,pending,overdue:{count,value}}}` |
| `GET /financial/entries/{id}` | — | — | `Entry` + `transfer`, `bill {id,number,status}`, `recurrenceCount` |
| `POST /financial/entries` | — | `direction`\* (`IN`\|`OUT`), `kind` (IN: `STANDALONE`\|`ADVANCE`\|`HONORARY`; OUT: `STANDALONE`\|`CLIENT_EXPENSE`), `settled`, `dueDate`\*, `settledAt`, `counterpartId`\*, `description`\* (≤500), `value`\* (>0), `documentNumber` (≤60), `categoryId`\*, `costCenterId`, `accountId`\*, `matterId`, `recurringMonthly` | 201 `Entry` + `createdIds[]` (12 com recorrência) |
| `PUT /financial/entries/{id}` | — | os mesmos opcionais (sem `direction`/`recurringMonthly`) + `scope` (`this`\|`following`) | `Entry`. 422 `ENTRY_IS_TRANSFER`, `ENTRY_FROM_BILL`; 409 `ENTRY_HAS_CHARGE` |
| `DELETE /financial/entries/{id}?scope=this\|following` | — | — | 204. 422 `ENTRY_FROM_BILL`; 409 `ENTRY_HAS_PAID_CHARGE`, `ENTRY_HAS_CHARGE` |
| `POST /financial/entries/{id}/settle` | — | `date`\*, `accountId` | 200 `Entry`. 422 `ENTRY_IS_TRANSFER`; 409 `ENTRY_HAS_CHARGE` |
| `POST /financial/entries/{id}/unsettle` | — | — | 200 `Entry` |
| `POST /financial/entries/{id}/attachments` | — | multipart `files` (≤20, ≤25 MB cada) | 201 `Entry` (`attachments:[{id,index,name}]`); 402 armazenamento |
| `GET /financial/entries/{id}/attachments/{index}` | — | — | arquivo |
| `DELETE /financial/entries/{id}/attachments/{attachmentId}` | — | `attachmentId` = hash `id` | `Entry`; 409 `ATTACHMENTS_CHANGED` |
| `POST /financial/transfers` | — | `fromAccountId`\*, `toAccountId`\*, `date`\*, `value`\*, `documentNumber`, `description`\*, `responsibleId`\* | 201 transferência + `entries[]` |
| `GET/DELETE /financial/transfers/{id}` | — | — | transferência / 204 |
| `GET /financial/cash-flow` | sim | `year` (2000–2100), `accountIds`, `costCenterIds` (CSV) | `{year, currentMonth, months[{index,label,kind}], openingBalance: Cell[12], inflows/outflows: [{categoryId,name,color,parentName,values: Cell[12]}], inflowTotal, outflowTotal, transfers: Cell[]\|null, periodBalance, closingBalance}`; `Cell = {realized, forecast}` |
| `GET /financial/cash-flow/export` | sim | idem | XLSX |
| `GET /financial/to-bill` | sim | `q` | `{items:[{clientId,clientName,expenses,honoraries,total,itemsCount}], totals:{expenses,honoraries,total}}` |
| `GET /financial/to-bill/{clientId}` | sim | — | `{client, honoraries[], expenses[], taxRules, simplesNacional}` |
| `POST /financial/bills/preview` | sim | `clientId`\*, `honoraryIds[]`, `expenseIds[]` | 200 `{honoraries, expenses, gross, net, taxes:{taxableBase,expensesTotal,totalRetained,simplesNacional,items[{name,pct,base,value,applied}]}, retainedCents, taxableCents}` |
| `POST /financial/bills` | sim | `clientId`\*, `honoraryIds[]`, `expenseIds[]` (ao menos um), `dueDate`\*, `notes` (≤2000) | 201 `BillDetail`. 409 `BILL_ITEMS_UNAVAILABLE`, `BILL_NUMBER_TAKEN` |
| `GET /financial/bills` | sim | `month` (`AAAA-MM`, por emissão), `status` (CSV de `OPEN`,`OVERDUE`,`PAID`,`CANCELED`), `clientId`, `q` (nome ou nº) | `{items: Bill[] (+entry, statusLabel), count, totals:{gross,net,paid}}` (sem paginação) |
| `GET /financial/bills/{id}` | sim | — | `BillDetail` (honorários, despesas, `entry` com dados da cobrança) |
| `POST /financial/bills/{id}/mark-paid` | sim | `date`\*, `accountId` | 200. 409 `BILL_CANCELED` |
| `POST /financial/bills/{id}/reopen` | sim | — | 200. 409 `BILL_NOT_PAID` |
| `POST /financial/bills/{id}/cancel` | sim | — | 200. 409 `BILL_PAID`, `BILL_CANCELED`, `BILL_HAS_CHARGE` |
| `GET /financial/bills/{id}/pdf?layout=grouped\|separated` | sim | — | PDF |
| `GET/PUT /office/billing-settings` | sim | `nextInvoiceNumber`\* (≥1), `serviceType`, `notes`, `taxes[{name,pct 0–100,minRetention}]` (≤10), `simplesNacional` (parcial) | exige **`admin.access`** (controller do escritório) |

Honorários e despesas (`honoraries.access` + plano `billing`; visibilidade por processo/atendimento para quem não tem `canAccessFinancial`):

| Método e caminho | Entrada | Resposta |
| --- | --- | --- |
| `GET /honoraries`, `GET /expenses` | `limit` (1–200, padrão 50), `cursor`, `q`, `clientId`, `matterId`, `consultationId`, `responsibleId`, `status` (CSV), `kind`, `from`, `to` | `{items, nextCursor, total}`. Honorário: `kind` (`FIXED`\|`SUCCESS_PERCENTAGE`), `status` (`TO_BILL`,`BILLED`,`RECEIVED`,`PENDING_SUCCESS`), `value`, `successPct`, `receivedValue`, `client/matter/consultation`. Despesa: `kind` (`CLIENT_EXPENSE`\|`ADVANCE`), `status` (`TO_REIMBURSE`,`BILLED`,`REIMBURSED`,`ADVANCED`), `attachments[{id,index,name}]` |
| `POST /honoraries` | `kind`, `items[{dueDate,value,description,recurringMonthly}]` (≤60; FIXED exige ≥1), `successPct` (0–100, êxito), `alertOnClose`, `description` (obrigatória no êxito), `matterId`\|`consultationId` (um deles), `clientId`\*, `responsibleId`\* | 201 lista criada |
| `PUT /honoraries/{id}`, `DELETE` | campos opcionais | 409 `HONORARY_BILLED` |
| `POST /expenses` | JSON **ou** multipart com `data` (JSON) + arquivos `files.<linha>` (≤30): `kind`, `items[{date,value,description}]` (1–60), vínculos | 201 lista |
| `PUT/DELETE /expenses/{id}` | — | 409 `EXPENSE_BILLED` |
| `POST /expenses/{id}/attachments`, `GET …/{index}`, `DELETE …/{index}?id=<hash>` | multipart (≤20 arquivos, 25 MB) | 409 `ATTACHMENTS_CHANGED` |
| `GET /billing/summary` | `clientId`, `matterId`, `consultationId` | `{honoraries:{count,gross,billedReceivedNet,toBillNet,toBillGross}, expenses:{count,reimbursed,toReimburse}, advances:{count,advanced,used,balance}}` |

---

## 2. Cobranças (`/app/charges`) — escritório cobrando os seus clientes (Asaas ou Efí)

### 2.1 Telas

| Rota SPA | Mostra | Condição |
| --- | --- | --- |
| `/app/charges` | Sem conta credenciada: estado vazio "Credencie uma conta…" (leva a Financeiro › Configurações › Contas). Com conta: seletor de conta, resumo (Indicadores/Gráfico: recebidas, confirmadas, aguardando, vencidas com valor, líquido, clientes e participação), lista paginada, botão "Adicionar cobrança". Na Efí: carnês agrupados em uma linha (`id = carnet:<id>`), sincronização do espelho e painel de detalhe. | `financial.access` |
| Aba Cobranças do contato (`ContactDetailPage`) | Cobranças do contato em todas as contas credenciadas | `financial.access` e provedor com `contactLinks` |
| `/app/financial/charges` | redireciona para `/app/charges` | — |

### 2.2 Ações

| Ação | Chamada | Observação |
| --- | --- | --- |
| Filtros: período por vencimento (`Este mês`, `Mês passado`, `Próximo mês`, `Últimos 30 dias`, `Este ano`, `Todo o período` → `from`/`to`), situação (`RECEIVED`,`CONFIRMED`,`PENDING`,`OVERDUE`,`OTHER`), forma de pagamento, origem (Efí: `ORVYA`\|`PROVIDER`), busca (nome, e-mail, descrição) | `GET /financial/charges` | ordenação por coluna: `name`, `value`, `description`, `billingType`, `dueDate`, `created`; `dir` |
| Nova / editar cobrança (cliente\*, conta\*, forma, valor ≥ R$ 5, vencimento ≥ hoje, juros %, multa %/fixa, desconto %/fixo + dias, descrição ≤500, Correios, parcelas 1–12 com parcela ≥ R$ 5) | `POST /financial/charges`, `PUT /financial/charges/{id}` | Efí: carnê (`CARNET`) sem desconto, multa só %, sem Correios; editar só o vencimento. Cobrança gerada por lançamento/fatura não se edita aqui. |
| Por linha: Imprimir/Baixar boleto, Detalhar, Vincular a lançamento, Vincular contato, Enviar por e-mail, Compartilhar por WhatsApp (link do `invoiceUrl`), Replicar carnê, Cancelar carnê, Remover | vários (abaixo) | `editable`/`removable`/`printable` vêm na linha |
| Lote (até 50 por chamada; a SPA fatia): Editar (Asaas), Alterar vencimentos, Emitir/consultar NFS-e (Asaas), Marcar como pagas (Efí), Anotação (Efí), E-mail (Efí), WhatsApp, Replicar carnês (Efí), Vincular a lançamentos (Efí), Imprimir/Baixar boletos, Remover | `bulk-delete`, `boletos`, `due-date`, `settle`, `notes`, `resend` | — |
| Nota fiscal (Asaas) | `GET/POST /financial/charges/{id}/invoice`, `GET …/municipal-services` | |
| Sincronizar (Efí) | `GET/POST /financial/charges/sync` | consulta do status a cada 60 s |
| Exportar CSV | `GET /financial/charges/export` (em Relatórios) | |

### 2.3 Contrato HTTP — Cobranças (todas com `financial.access`; **sem** exigência de função do plano no código)

| Método e caminho | Entrada | Resposta / erros |
| --- | --- | --- |
| `GET /financial/charges/summary` | `accountId`\*, `from`, `to`, `billingType`, `source`, `fresh` (`true` ignora cache) | `{accountId, provider, environment, capabilities, total, groups:{RECEIVED,CONFIRMED,PENDING,OVERDUE:{value,netValue,count,customers,share}}}` |
| `GET /financial/charges` | acima + `status`, `q` (≤120), `sort`, `dir`, `page` (≥1), `pageSize` (1–100, padrão 20) | `{items: ChargeRow[], total, totalValue, existing, page, pageSize}`. `ChargeRow`: `id`, `customerId/Name/Email`, `contactId`, `value`, `netValue`, `description`, `billingType(+Label)`, `status(+Label)`, `group`, `dueDate`, `paymentDate`, `dateCreated`, `invoiceUrl`, `bankSlipUrl`, `installment`, `installmentNumber`, `postalService`, `fine`, `interestPct`, `discount`, `origin` (`entry`\|`bill`\|null), `source`, `editable`, `removable`, `printable`, `invoice`, `kind` (`CHARGE`\|`CARNET`), `carnet {id,parcels,paid,nextDueDate}` |
| `GET /financial/charges/export` | mesma query | CSV `cobrancas-AAAA-MM-DD.csv` |
| `GET /financial/charges/boletos` | `accountId`\*, `ids` (CSV, 1–50) | PDF (inline); cabeçalho `X-Boletos-Indisponiveis` com os ids sem boleto; 422 `BOLETO_UNAVAILABLE` |
| `POST /financial/charges` | `accountId`\*, `contactId`\*, `billingType`\* (`UNDEFINED`,`BOLETO`,`CREDIT_CARD`,`PIX`,`CARNET`), `value`\* (≥5), `dueDate`\*, `interestPct` (0–100), `fine {type PERCENTAGE\|FIXED, value}`, `discount {type, value, dueDateLimitDays 0–60}`, `description`, `postalService`, `installmentCount` (1–12) | 201 `ChargeRow`. 422 `ACCOUNT_NOT_CREDENTIALED`, campo `dueDate`/`contactId`/`billingType`/`installmentCount`/`discount`/`fine`/`postalService`, `CONTACT_MISSING_DOCUMENT` (`details.contactId/contactName`) |
| `PUT /financial/charges/{id}` | mesmos campos sem `contactId`/parcelas | 422 `CHARGE_LINKED`, `CHARGE_UNSUPPORTED`; 409 `CHARGE_NOT_EDITABLE` |
| `DELETE /financial/charges/{id}?accountId=` | — | 204. 409 `CHARGE_ALREADY_PAID`, `CHARGE_NOT_REMOVABLE` |
| `POST /financial/charges/bulk-delete` | `accountId`\*, `ids[]` (1–50; `carnet:<id>` cancela as parcelas em aberto) | 200 `{removed, failed:[{id,message}]}` |
| `GET /financial/charges/{id}/detail?accountId=` | — | `{provider, charge: ChargeRow, customer {name,document,email,phone,address}, history[{at,message}], items[], links {view,pdf}, carnet, createdAt}` (Efí; 422 `CHARGE_UNSUPPORTED` no Asaas) |
| `GET /financial/charges/carnets/{carnetId}?accountId=` | — | `{id, status, statusLabel, value, parcelsCount, paid, nextDueDate, customer, history, items, links {view,pdf,cover}, parcels[]}` |
| `POST /financial/charges/carnets/{carnetId}/cancel` | `accountId` | 200 |
| `POST /financial/charges/{id}/settle` | `accountId` | 200; 409 `CHARGE_NOT_EDITABLE` |
| `POST /financial/charges/{id}/due-date` | `accountId`, `dueDate` (> hoje) | 200 |
| `POST /financial/charges/{id}/notes`, `…/carnets/{id}/notes` | `accountId`, `description` (1–255) | 200 |
| `POST /financial/charges/{id}/resend`, `…/carnets/{id}/resend` | `accountId`, `email` (válido) | 200 |
| `POST /financial/charges/{id}/link-entry` | `accountId`, `entryId` (entrada IN da mesma conta e mesmo valor) | 200; 409 `CHARGE_ALREADY_LINKED`, `CHARGE_NOT_EDITABLE`, `ENTRY_ALREADY_SETTLED`, `CHARGE_ALREADY_EXISTS`; 422 `CHARGE_INVALID_ENTRY`, `CHARGE_WITHOUT_CUSTOMER` |
| `GET /financial/charges/{id}/contact?accountId=` | — | `{payer{name,document,email}, linked, candidates[{id,name,kind,email}], duplicate}` |
| `POST /financial/charges/{id}/contact` | `accountId`, `contactId` | `{contact, linked}`; 409 `CHARGE_CONTACT_HAS_CUSTOMER` |
| `POST /financial/charges/{id}/contact/new` | `accountId` | 201 `{contact, linked, created}`; 422 `CHARGE_PAYER_UNKNOWN`; 409 `CONTACT_DOCUMENT_EXISTS` |
| `GET /financial/charges/contacts/{contactId}` | — | `{items: (ChargeRow + accountId, accountName)[], accounts[{id,name,provider,error?}]}` |
| `GET /financial/charges/{id}/invoice?accountId=` | — | `{invoice|null, canIssue, defaults{serviceDescription,value,effectiveDate,customerName}}`; 422 `ASAAS_INVOICES_UNAVAILABLE` |
| `POST /financial/charges/{id}/invoice` | `accountId`, `serviceDescription`\* (≤2000), `observations` (≤1000), `value`\* (>0), `deductions`, `effectiveDate` (≥ hoje), `municipalServiceId/Code`, `municipalServiceName`\*, `taxes {retainIss, iss, pis, cofins, csll, inss, ir}` | 201; 409 `CHARGE_REFUNDED`, `INVOICE_ALREADY_EXISTS` |
| `GET /financial/charges/municipal-services` | `accountId`, `q` | `[{id, description, issTax}]`; 422 `ASAAS_FISCAL_INFO_MISSING` |
| `GET /financial/charges/sync?accountId=` / `POST` `{accountId}` | — | `{supported, syncedAt, from, external}` (+`listed`, `written` no POST) |

Emissão a partir de lançamento/fatura (rota "neutra"; `asaas-charge` é sinônimo):

| Método e caminho | Entrada | Resposta / erros |
| --- | --- | --- |
| `POST /financial/entries/{id}/charge`, `POST /financial/bills/{id}/charge` | `billingType` (`BOLETO`\|`PIX`\|`UNDEFINED`, padrão BOLETO), `dueDate`, `notifyClient` | 201 `{entryId, billId, accountId, chargeExternalId, status, billingType, value, dueDate, invoiceUrl, bankSlipUrl, identificationField, pix {payload, expiresAt}\|null, simulated, environment}`. 409 `CHARGE_IN_PROGRESS` (trava 5 min), `CHARGE_ALREADY_EXISTS`, `ENTRY_ALREADY_SETTLED`, `BILL_NOT_OPEN`; 422 `CHARGE_INVALID_ENTRY`, `ACCOUNT_NOT_CREDENTIALED`, `CONTACT_MISSING`, `CONTACT_MISSING_DOCUMENT`, `DUE_DATE_PAST` |
| `GET …/charge` | — | mesma visão; 404 "Nenhuma cobrança emitida." |
| `DELETE …/charge` | — | 204; 409 `CHARGE_ALREADY_PAID` |
| `POST …/charge/simulate-payment` | `event` (`PAYMENT_RECEIVED`,`PAYMENT_CONFIRMED`,`PAYMENT_OVERDUE`,`PAYMENT_REFUNDED`) | só sandbox/simulado (409 `NOT_SANDBOX`) |

Credenciamento da conta (`/financial/accounts/{id}/charge-provider`, alias `/asaas`; leitura com `financial.access`, **escrita exige também `isAdmin`** — 403 "Somente administradores podem credenciar contas…"):

| Método e caminho | Entrada | Resposta |
| --- | --- | --- |
| `GET …/charge-provider` | — | `{accountId, accountName, provider, enabled, environment, keyMasked, walletId, status (ACTIVE\|WEBHOOK_PENDING\|ERROR), webhookUrl, webhookId, lastEventAt, credentialedAt, lastCheckAt, settings, capabilities, listSorts, contactLinks, providers, simulatedAvailable, platformMode}` |
| `POST …/test` | Asaas: `provider:'ASAAS'` (opcional), `environment` (`SANDBOX`\|`PRODUCTION`\|`SIMULATED`), `apiKey` (sem espaços, ≤300). Efí: `provider:'EFI'`, `environment`, `clientId`, `clientSecret` | 200 `{ok, walletId?, balance?, error?, code?}` |
| `POST …/connect` / `PUT …/charge-provider` | credenciais + `settings` parcial | 200 visão + `webhook {status, manualSetup {url, token}?}`; 409 `CHARGE_PROVIDER_IN_USE`; 422 `SIMULATED_NOT_ALLOWED`, `<PROVIDER>_TEST_FAILED` |
| `PUT …/settings` | `finePct` (0–10), `interestPct` (0–10), `discount {value,type,dueDateLimitDays}`, `instructions` (≤500), `notifyPayer`, `registerFees`, `daysToWriteOff` (0–120) | visão |
| `POST …/webhook/verify` | — | 200 `{status}` |
| `DELETE …/charge-provider` | — | 204 |
| `GET/POST/DELETE /financial/efi/{accountId}/certificate`, `POST …/certificate/test` | upload multipart `file` (≤64 KB, .p12) — escrita só administrador | `{accountId, environment, required, present, fingerprint, expiresAt, expiringSoon, expired, available, statementSyncedAt, probes[]}` |
| `GET /financial/efi/{accountId}/balance?fresh=` · `GET …/statement` (`from`,`to`,`direction`,`q`,`page`,`pageSize` ≤200) · `POST …/statement/sync` · `GET …/statement/export` (CSV) · `GET …/statement/{lineId}` · `GET …/statement/{lineId}/receipt` (PDF inline) | — | saldo e extrato Pix da Efí; na SPA só aparecem no cartão do certificado e em Relatórios (formato exato **a confirmar**) |

---

## 3. Cálculos (`/app/calculos/...`)

### 3.1 Telas

| Rota SPA | Mostra | Condição |
| --- | --- | --- |
| `/app/calculos` | Com `rgpsCalculations`: cartões Atualização judicial, Utilidades, RGPS Benefícios, RGPS Atrasados, Meus cálculos. Sem ela (ou com `q`/`status`/`matterId`/`contactId` na URL): a própria lista de atualização judicial. | plano `calculations` |
| `/app/calculos/atualizacao` | Lista de cálculos de atualização (busca, situação `DRAFT`/`COMPUTED`/`STALE`, vínculo com processo/pessoa, total) | plano `calculations` |
| `/app/calculos/novo`, `/app/calculos/:id` | Editor: descrição (≤400), data de atualização, índice, deflação, juros, multa, honorários, art. 523, campo livre, grade de parcelas (até 480: data, valor — negativo = pagamento —, juros a partir de, descrição ≤50, tipo Débito/Custas); vínculo com processo e pessoa | idem |
| `/app/calculos/:id/memoria` | Memória de cálculo do último resultado; baixar PDF, salvar PDF em Documentos | idem |
| `/app/calculos/meus` | Biblioteca unificada (atualização + RGPS), filtro por tipo, busca | + `rgpsCalculations` |
| `/app/calculos/rgps/beneficios[/:id]` | RGPS Benefícios (tempo de contribuição e RMI): segurado, períodos, salários, leitura de CNIS/carta/RDCTC/PAP/PrevJud/.calc | + `rgpsCalculations` |
| `/app/calculos/rgps/atrasados[/:id]` | RGPS Atrasados / Valor da causa (segmentado) | + `rgpsCalculations` |
| `/app/calculos/rgps/utilidades` | Tempo especial (pesquisa nos decretos), Calculadoras (intervalo, prescrição, conversões — **cálculo local na SPA, a confirmar**), Simuladores (tabelas de reajuste e limites), Segmentador de PDF, Extrator de padrões (regex local: NB, CPF, CNPJ, NIT, CNJ, datas, competências, valores) | + `rgpsCalculations` |

### 3.2 Ações

| Ação | Chamada |
| --- | --- |
| Lista: busca, filtro de situação, paginação por offset; lote: Baixar PDFs (não rascunho), Duplicar, Recalcular, Excluir | `GET /calculations`, `GET /calculations/{id}/pdf`, `POST …/duplicate`, `POST …/run`, `DELETE` |
| Editor: Salvar, Calcular (salva e roda), Duplicar, Excluir; índices disponíveis com cobertura | `POST/PUT /calculations`, `POST /calculations/{id}/run`, `GET /calculations/indices` |
| Memória: Baixar PDF, Salvar em Documentos | `GET /calculations/{id}/pdf`, `POST /calculations/{id}/save-pdf` |
| RGPS: Salvar, Calcular (fila; consulta a cada 3 s enquanto `QUEUED`/`RUNNING`), Duplicar, Excluir, baixar e salvar demonstrativos (`tempo`, `rmi`, `atrasados`, `alcada`) | `/rgps-calculations…` |
| RGPS: ler documento (envia arquivo, acompanha a leitura e preenche a tela; nada é gravado) | `POST /rgps/readings/{type}`, `GET /rgps/readings/{id}` |
| Utilidades: pesquisa de tempo especial, tabelas, segmentar PDF | `GET /rgps/special-time`, `GET /rgps/tables/{table}`, `POST /rgps/pdf-split` |

### 3.3 Contrato HTTP — Cálculos de atualização (sem permissão granular; plano `calculations`, senão 403 `FEATURE_DISABLED` "Seu plano não inclui Cálculos.")

Visibilidade: cálculo sem processo é de todos; com processo, segue a visibilidade do processo. Editar, rodar, duplicar
e excluir só o autor ou perfil `COORDINATOR` (`canManage`; senão 403).

| Método e caminho | Entrada | Resposta / erros |
| --- | --- | --- |
| `GET /calculations` | `q` (≤400), `status`, `matterId`, `contactId`, `offset`, `limit` (1–100, padrão 25) | `{items:[{id, description, updateDate, status, createdById, updatedAt, matter, contact, grandTotalDisplay, results, canManage}], total, offset, limit}` |
| `GET /calculations/indices` | — | `{items:[{code, label, firstDate, coveredThrough, available, unavailableReason}]}` |
| `POST /calculations` / `PUT /calculations/{id}` | envelope `{input, matterId?, contactId?, expectedUpdatedAt? (PUT, ISO)}`; `input = {description, updateDate, index (IPCA, IPCA_15, IPCA_E, INPC, IGP_M, IGP_DI, IPA_DI, IPC_DI, IPC_FIPE, IPC_IBGE, CDI_MENSAL, CDI_DIARIO, NONE), deflate, interest ({kind: NONE\|COUNTING{ratePct,period DAY\|MONTH\|YEAR,compound,proRata}\|LEGAL_RATE_TEMA1368\|LEGAL_RATE_12_6{cutover12Date?,legalRateStartDate?}\|SAVINGS\|SELIC_DAILY}), penalty {percent, onInterest, onFutureInstallments}, attorneyFee {type PERCENT\|FIXED, value, onPenalty}, article523 (NONE\|FINE\|FINE_AND_FEES), freeField {description,value}\|null, items[{seq, date, value, interestFrom, description, kind DEBIT\|COST}]}` — **números como string** (número JSON é recusado) | 201/200 `{id}`. 422 `CALCULATION_INVALID` com `details.errors[]` (códigos do motor: `INVALID_FIELD`, `INVALID_NUMBER`, `OUT_OF_RANGE`, `INVALID_UPDATE_DATE`…); 409 `CALCULATION_CHANGED`; campo `matterId`/`contactId` |
| `GET /calculations/{id}` | — | `{id, status, updatedAt, input, matter, contact, canManage, lastResult (ComputeResponse\|null)}` |
| `POST /calculations/{id}/run` | — | 201 `{input, result, computedAt, indexVersions, resultId}`; `result` traz parcelas, custas, avisos e `summary.grandTotal/grandTotalDisplay` (DecimalString) |
| `POST /calculations/{id}/duplicate` | — | 201 `{id}` |
| `DELETE /calculations/{id}` | — | 200 `{ok:true}` |
| `GET /calculations/{id}/pdf` | — | PDF "Descrição - DD-MM-AAAA.pdf"; 409 `CALCULATION_DRAFT`; limite 10/min por usuário |
| `POST /calculations/{id}/save-pdf` | — | 201 `{documentId}`; 403 `FEATURE_DISABLED` sem plano `documents`; conta no armazenamento |
| `POST /calculations/compute`, `POST /calculations/pdf` | entrada sem salvar | simulação/PDF sem gravar — **não usados pela SPA atual** |

### 3.4 Contrato HTTP — RGPS / Fábrica de Cálculos (plano `calculations` **e** `features.rgpsCalculations`; senão 403 `FEATURE_DISABLED`)

| Método e caminho | Entrada | Resposta / erros |
| --- | --- | --- |
| `GET /rgps/status` | — | `{active, tables, message}` (sem chave na Fábrica: `active=false`) |
| `GET /rgps-calculations` | `q`, `kind` (`BENEFICIOS`\|`ATRASADOS`\|`VALOR_CAUSA`), `status` (`DRAFT`,`QUEUED`,`RUNNING`,`COMPUTED`,`FAILED`), `matterId`, `contactId`, `offset`, `limit` (≤100, padrão 30) | `{items:[{id, kind, kindLabel, description, status, summaryLabel, summaryValue (string decimal), matter, contact, updatedAt, computedAt, canManage}], total, offset, limit}` |
| `GET /saved-calculations` | `q`, `type` (`DEBT` ou um kind), `matterId`, `contactId`, `offset`, `limit` | `{items:[{id, type, typeLabel, description, status, summaryLabel, summaryValue, matter, contact, updatedAt, canManage}], …}` |
| `POST /rgps-calculations` / `PUT …/{id}` | `kind`\*, `description` (≤400), `matterId`, `contactId`, `input` (objeto livre da Fábrica, ≤4 MB; campos por tipo em `RgpsCatalog::*_KEYS`), `options {calcularRmi?, porGrupos?}`, `expectedUpdatedAt` | 201/200 `{id}`; 409 `CALCULATION_CHANGED`; campo `kind` (não troca), `input` |
| `GET /rgps-calculations/{id}` | — | `{id, kind, kindLabel, description, status, input, options, result (só COMPUTED), messages[], error {code,message}\|null, permalinks, pdfs[{part,label,name,pages,size}], summary {label,value}, matter, contact, canManage, createdAt, updatedAt, queuedAt, computedAt}` |
| `POST /rgps-calculations/{id}/run` | — | 200 visão com `status=QUEUED`; 409 `RGPS_RUNNING`; 422 `RGPS_INTEGRATION_OFF`, `RGPS_REJECTED`; 429 (60/10 min por escritório); 503 `RGPS_UNAVAILABLE` |
| `POST …/{id}/duplicate`, `DELETE …/{id}` | — | `{id}` / `{ok:true}` |
| `GET …/{id}/pdf/{part}` | `part` = `tempo`\|`rmi`\|`atrasados`\|`alcada` | PDF; 404 se não gerado |
| `POST …/{id}/save-pdf/{part}` | — | 201 `{documentId}`; exige plano `documents` |
| `POST /rgps/readings/{type}` | `type` = `cnis`,`carta`,`rdctc`,`pap`,`prevjud`,`calc-tempo`,`calc-rmi`,`calc-atrasados`; multipart `file` (≤20 MB; PDF/TXT/JSON conforme tipo) | **202** `{id}` (`rgps-reading-…`); 40/10 min por escritório; aceito com escritório somente leitura |
| `GET /rgps/readings/{id}` | — | `{state: running}` \| `{state: done, result, messages}` \| `{state: failed, error}`; só quem enviou |
| `GET /rgps/special-time` | `termo` (≤200), `decretos` (CSV), `tipos` (`AGENTE_NOCIVO`,`CATEGORIA_PROFISSIONAL`), `page`, `size` (≤50) | `{items[], page {current,last,size,count}}`; 120/10 min |
| `GET /rgps/tables/{table}` | `table` = `limites`\|`reajuste`; `competenciaInicial`, `competenciaFinal` (`AAAA-MM`) | `{items[]}` |
| `POST /rgps/pdf-split` | multipart `file` (PDF ≤80 MB) + `ranges` ("1-3, 4, 5-12") | 200 PDF ou ZIP; 30/10 min |

---

## 4. Análise com IA e créditos da IA

### 4.1 Onde aparece (não há rota própria; componentes embutidos)

| Lugar | Tarefa (`kind`) | `id` enviado |
| --- | --- | --- |
| Detalhe/lista de publicações (`PublicationAiPanel`) | `PUBLICATION` (resumo, ato, providência, prazo, audiência, urgência, sugestões de atividade) | id da publicação |
| Processo › visão geral (`MatterAiSummaryCard`, `MatterAiToolsCard`) | `MATTER_SUMMARY`, `DRAFT` (minuta: tipo, orientações ≤4000, até 5 documentos, modelo), `CASE_LAW` (pergunta 10–1000) | id do processo |
| Processo › histórico (`MovementExplainModal`) | `MOVEMENT_CLIENT` (texto ao cliente; editar ≤3000, publicar/despublicar no Portal) | id do andamento |
| Documentos (`DocumentAiModal`) | `DOCUMENT` (leitura), `DOCUMENT_REVIEW` (revisão de peça) — PDF, DOCX, texto ou documento do Orvya | id do documento |
| Configurações › Escritório | `OfficeAiCard` (provedores que recebem os dados) e `OfficeAiCreditsCard` (créditos) | — |
| Cadastro de contato / processo | opção de não usar IA (`aiOptOut`) e segredo de justiça (bloqueiam a análise) | — |

Ações comuns: Analisar, Refazer/Atualizar (`refresh:true`, cobra de novo), avaliação positiva ou negativa, copiar; minuta: salvar como
documento do processo. A tela consulta `latest` a cada **2 s** enquanto `QUEUED`/`RUNNING`. Resultado `stale` = item
mudou depois da análise. Ao lado do botão, com créditos ligados: custo da tarefa e saldo; rodapé "Usou N créditos".

### 4.2 Contrato HTTP — Análise

Disponível com plano `aiAnalysis` e integração pronta (senão 403 `FEATURE_DISABLED`). Não há permissão granular de
papel; a visibilidade do item (processo, publicação, documento) é conferida no serviço. `/auth/me`: `features.aiAnalysis`,
`features.aiAnalysisSetup`, `features.aiCredits`.

| Método e caminho | Entrada | Resposta / erros |
| --- | --- | --- |
| `POST /ai-analyses` | `kind`\* (`PUBLICATION`,`MATTER_SUMMARY`,`MOVEMENT_CLIENT`,`DOCUMENT`,`DRAFT`,`DOCUMENT_REVIEW`,`CASE_LAW`), `id`\* (≤200), `refresh`, `options {type (PETICAO_INICIAL, CONTESTACAO, REPLICA, MANIFESTACAO, RECURSO, CONTRARRAZOES, EMBARGOS_DECLARACAO, ACORDO, NOTIFICACAO, CONTRATO_HONORARIOS, PROCURACAO, OUTRO), instructions ≤4000, documentIds ≤5, templateId, question ≤1000}` | 200 `AiAnalysis` (reaproveita a em andamento ou a pronta sem mudança). 422 `AI_BLOCKED`, `AI_BUDGET`, `AI_OFFICE_BUDGET`, `AI_CREDITS` (`details.needed/balance`), `AI_DOCUMENT_FORMAT`, `AI_DOCUMENT_TOO_LARGE`, campos `options.*`; 429 (40/10 min por usuário) |
| `GET /ai-analyses/latest?kind=&id=` | — | `{analysis: AiAnalysis\|null, blockedReason}` |
| `GET /ai-analyses/{id}` | — | `AiAnalysis` = `{id, kind, status (QUEUED\|RUNNING\|DONE\|FAILED), result (por tipo), errorMessage, model, modelLabel, stale, options, feedback, creditsCharged, requestedByName, createdAt, finishedAt}` + em `MOVEMENT_CLIENT`: `clientText, publishedAt, publishedByName, canPublish` |
| `PUT /ai-analyses/{id}/feedback` | `value` (`UP`\|`DOWN`\|null) | `AiAnalysis`; 422 `AI_ANALYSIS_NOT_DONE` |
| `PUT /ai-analyses/{id}/client-text` | `text` (≤3000), `publish` | `AiAnalysis`; 422 `AI_ANALYSIS_KIND`, `AI_ANALYSIS_NOT_DONE`; publicar exige poder editar o processo |
| `DELETE /ai-analyses/{id}/publication` | — | `AiAnalysis` |
| `POST /ai-analyses/{id}/document` | — | 200 `{analysis, document}` (só `DRAFT` pronta) |
| `GET /office/ai-analysis` | — | `{offered, providers[]}` |

Formatos de `result`: `PUBLICATION {summary, act, actLabel, actDescription, action, deadline, hearing, urgency, attention[], confidence, suggestions[], notes[]}`;
`MATTER_SUMMARY {summary, current, timeline[{date,event}], nextSteps[], attention[], notes[]}`; `MOVEMENT_CLIENT {texto, internalNote, notes[]}`;
`DOCUMENT`/`DOCUMENT_REVIEW {sections[{title, parts[{text, citations[{quote,page,endPage,url?,title?}]}]}], citedParts, flags?[], notes[]}`;
`DRAFT {title, html, pending[], flags[], remarks, typeLabel, savedDocumentId, notes[]}`; `CASE_LAW {sections, citedParts, sources[{url,title}], searches, notes}`.

### 4.3 Créditos da IA — fluxo de compra (relevante para In-App Purchase)

| Item | Como está no código |
| --- | --- |
| Ativação | Função do plano `aiCredits` e análise oferecida ao escritório. Sem `aiCredits`, a análise roda sem créditos (só tetos diários em dólar). |
| Origem do saldo | Lotes: avaliação grátis (`TRIAL`), franquia mensal do plano (`PLAN`, não acumula), pacote comprado (`PURCHASE`, validade padrão 12 meses), concessão do Orvya (`GRANT`). |
| Débito | Custo fixo por tarefa no pedido (padrões: publicação 1, andamento 1, resumo 2, leitura 2 + 2/10 págs., revisão 3 + 2/10 págs., jurisprudência 5, minuta 15); falha devolve. |
| Quem compra | Só `plan.manage` (administrador). Demais veem saldo e "Peça a um administrador". |
| **Pagamento** | **Dinheiro real, fora da Apple**: `POST /office/ai-credits/purchase {packId}` cria uma fatura da plataforma `PlatformInvoice` de tipo `AI_CREDITS` (id `aic_…`) e uma cobrança `UNDEFINED` no **Asaas da plataforma Orvya**, vencimento em 3 dias (ajustável). A SPA abre o `InvoicePayModal` do plano: **Pix** (`GET /subscription/invoices/{id}/pix` → QR e copia e cola), **boleto** (`GET /subscription/invoices/{id}/boleto`) ou **cartão digitado dentro do app** (`POST /subscription/invoices/{id}/card`, enviado ao Asaas sem tokenização; `cardInApp=true`), ou o link `invoiceUrl` do provedor. |
| Liberação | Webhook/conciliação do Asaas marca paga → lote criado e e-mail "Créditos de IA liberados". Vencida sem pagamento → cancelada e apagada no Asaas. Estorno/chargeback → lote perde o restante. Máx. 3 pedidos em aberto. |
| Pacotes | Configurados no Super Admin (até 6; `id`, `credits`, `price` em reais ≥ 5, `active`). Sugestão da doc: 100 por R$ 59, 300 por R$ 149, 1.000 por R$ 449 (decisão do dono, **a confirmar**). |

| Método e caminho | Permissão | Entrada | Resposta / erros |
| --- | --- | --- | --- |
| `GET /office/ai-credits` | qualquer membro | — | `{active:false}` ou `{active:true, balance (int), buckets[{id,source,sourceLabel,amount,remaining,expiresAt,note}], monthly, planName, renewsAt, usedThisMonth, costs[{kind,label,base,perStep,pageStep,includedPages}], packs[{id,credits,price,active}], packValidityMonths, openPurchases[PlanInvoice], movements[{id,kind,amount,balanceAfter,source,analysisKind,taskLabel,note,userName,createdAt}] (até 60), canBuy}` |
| `POST /office/ai-credits/purchase` | `plan.manage` | `packId`\* (≤40) | 200 `{invoice: PlanInvoice {id, kind, description, value "59.00", dueDate, status, billingType, invoiceUrl, bankSlipUrl, identificationField, issuanceStatus ISSUED\|VERIFYING\|FAILED, simulated, …}, summary}`. 403 `FEATURE_DISABLED`; 422 campo `packId`, `AI_CREDITS_OPEN_PURCHASES`, `AI_CREDITS_BILLING_DATA` (falta CPF/CNPJ); 502 `UPSTREAM_ERROR` |

---

## 5. Configurações do escritório (`/app/config/...`)

### 5.1 Telas (todas exigem `admin.access`; senão "Somente administradores do escritório acessam esta área.")

| Rota SPA | Mostra / ações |
| --- | --- |
| `/app/config` → `/app/config/office` | **Escritório**: dados (nome\* ≥2, CPF/CNPJ, OAB, CCM, telefone, e-mail, site, áreas de atuação ≤30, suspensão de prazos 20/12–20/01, endereço com CEP\*, rua\*, número\*, bairro\*, complemento, cidade\*, estado\*, país); logotipo (PNG/JPG/GIF ≤1 MB, enviar/remover); cartões de IA e créditos de IA; **Zona de perigo**: limpar dados do financeiro (digitar `LIMPAR`) e limpeza de conta (digitar o nome do escritório), ambos irreversíveis. |
| `/app/config/teams` | **Equipe**: lista de equipes com membros; criar/editar (nome\* ≤80, envolvidos ≥1); excluir (individual e lote). |
| `/app/config/access` | **Acesso** › Usuários: busca, "só ativos", vagas do plano (`usage.seats`); convidar (nome\*, e-mail\*, perfil\*, administrador, acesso ao financeiro, acesso a honorários); editar perfil/flags; desativar/reativar; excluir; reenviar convite; lote (reenviar, desativar, reativar, excluir). › Clientes (com plano `customerPortal`): convidar contato ao portal (contato\*, e-mail\*), desativar/reativar, reenviar. |
| `/app/config/tables[/<tipo>]` | **Tabelas** de títulos de atividade por tipo (`TASK`, `EVENT`, `DEADLINE`, `HEARING`): criar, editar, excluir (lote). |
| `/app/config/holidays` | **Feriados** por ano: adicionar (nome\* ≤120, data\*, abrangência `FORENSE`/`MUNICIPAL`/`ESTADUAL`, UF, cidade), remover. |
| Links que saem da área | Plano de uso → `/app/plan` (só `plan.manage`), Modelos → `/app/documents/templates`, Integrações → `/app/integrations`, Workflows → `/app/workflows` (plano `workflows`), Publicações → `/app/publications/settings`. |

### 5.2 Contrato HTTP — Escritório (classe com `admin.access`)

| Método e caminho | Entrada | Resposta / erros |
| --- | --- | --- |
| `GET /office` | — | dados do `Tenant` + `hasLogo` |
| `PUT /office` | `name`\*, `document` (CPF/CNPJ válido), `oabNumber`, `ccm`, `email`, `phone`, `website`, `address {type, zipCode, street, number, district, complement, city, state, country}\|null`, `practiceAreas[]` (≤30), `deadlineRecessSuspension` | visão do escritório |
| `GET /office/logo` · `POST /office/logo` (multipart `file`, ≤1 MB, PNG/JPG/GIF; 200 `{hasLogo:true}`) · `DELETE /office/logo` (204) | — | imagem / erros de campo `file` |
| `GET /office/usage` | — | `{limits, usage, seats {max, used, available}}` |
| `GET /office/members` | `q`, `activeOnly` | `[{id, userId, name, email, profile, isAdmin, canAccessFinancial, canAccessHonoraries, status (ACTIVE\|INVITED\|INACTIVE), isCustomerPortal, contactId, inviteExpiresAt, inviteCancelled, lastLoginAt, createdAt, isMe}]` (sem paginação, ordenado por nome) |
| `POST /office/members` | `name`\* (≥2), `email`\*, `profile`\*, `isAdmin`, `canAccessFinancial`, `canAccessHonoraries` (Colaborador não pode ser administrador) | 201 membro; 402 `PLAN_LIMIT_REACHED` (`maxUsers`); campo `email` (já cadastrado, desativado, cancelado, portal) |
| `PATCH /office/members/{id}` | `profile`, `isAdmin`, `canAccessFinancial`, `canAccessHonoraries`, `status` (`ACTIVE`\|`INACTIVE`) | membro; 422 `SELF_DEACTIVATE`, `INVITE_PENDING`, `INVITE_NOT_ACCEPTED`, `LAST_ADMIN`, `OWNER_PROTECTED` |
| `DELETE /office/members/{id}` | — | 200; 422 `SELF_DELETE` (responsabilidades vão para um administrador) |
| `POST /office/members/{id}/resend-invite` | — | 200; 422 `NOT_INVITED` |
| `GET/POST /office/portal-clients`, `PATCH …/{id}` (`status`), `POST …/{id}/resend-invite` | plano `customerPortal`; convite `contactId`\*, `email`\* | 422 `PORTAL_CONTACT_REMOVED`, `PORTAL_CONTACT_HAS_ACCESS`, campos `contactId`/`email` |
| `GET /office/teams`, `GET /office/teams/{id}` | — | `[{id, name, createdAt, members[{userId,name}]}]` |
| `POST /office/teams`, `PUT …/{id}` | `name`\* (≤80), `memberIds[]`\* (≥1, usuários do escritório) | campo `name` (duplicado) |
| `DELETE /office/teams/{id}` | — | 204; 422 `TEAM_HAS_OPEN_ACTIVITIES`, `TEAM_HAS_ACTIVE_MATTERS` |
| `POST /office/maintenance/cleanup-financial` | `confirm: "LIMPAR"` | 200 contagens removidas |
| `POST /office/maintenance/cleanup-account` | `confirm: <nome do escritório>` | 200 |
| `GET /office/security/sessions` | — | `[{id (16 chars), userId, userName, email, ip, userAgent, createdAt, lastSeenAt, current}]` (**não encontrei uso na SPA atual, a confirmar**) |
| `POST /office/security/logout-all` | — | 200 `{revoked}` (encerra sessões dos membros, exceto a atual) |

Tabelas e feriados (módulo Activities): `GET /activity-title-items/{type}` e `POST` (`name`\* ≤500, `defaultDescription` ≤10000)
sem exigência de papel; `PUT/DELETE /activity-title-items/{type}/{id}` com `admin.access`. `GET /holidays?year=` (1990–2100)
sem papel; `POST /holidays` (`date`, `name`, `scope`, `uf` 2 letras, `city`) e `DELETE /holidays/{id}` com `admin.access`.

---

## 6. Restrições por papel e plano (resumo)

| Área | Papel | Plano |
| --- | --- | --- |
| Lançamentos, transferências, anexos, listas de contas/categorias/centros | `financial.access` | nenhum (a aba aparece mesmo sem `financial`) |
| Fluxo de caixa, faturas, a faturar, criar/editar/excluir contas, categorias e centros | `financial.access` | `financial` |
| Faturamento (numeração e retenções) | `admin.access` | `financial` |
| Honorários, despesas, resumo de faturamento | `honoraries.access` (visibilidade por processo para quem não tem financeiro) | `billing` |
| Cobranças (listar, emitir, editar, lote, NFS-e) | `financial.access` | nenhum no código |
| Credenciar provedor, certificado Efí | `financial.access` + `isAdmin` | nenhum no código |
| Cálculos de atualização | nenhum; editar/rodar/excluir só autor ou `COORDINATOR` | `calculations` (+ `documents` para salvar PDF) |
| Cálculos RGPS e utilidades | idem | `calculations` + `rgpsCalculations` |
| Análise com IA | nenhum (visibilidade do item; publicar texto ao cliente exige editar o processo) | `aiAnalysis` (+ `publications` para publicação) |
| Créditos de IA: ver | qualquer membro | `aiCredits` |
| Créditos de IA: comprar | `plan.manage` (administrador) | `aiCredits` |
| Configurações do escritório, usuários, equipes, sessões, limpeza | `admin.access` | portal: `customerPortal` |
| Escritório suspenso/avaliação vencida | escrita bloqueada para todos; não administrador bloqueado por inteiro | — |

---

## 7. Observações para o app iOS

1. **Datas só-data**: decodificar `"YYYY-MM-DDT00:00:00.000Z"` como data de calendário em UTC (não converter para o fuso
   do aparelho, senão o vencimento recua um dia no Brasil). Enviar sempre `"YYYY-MM-DD"`. "Hoje" do servidor é no fuso
   de São Paulo (`BillingUtil::todayIsoSP`).
2. **Dinheiro**: usar `Decimal` a partir das strings; enviar string com ponto e até 2 casas. Não assumir centavos nem
   formato fixo de casas (registro vem `"123.5"`, total vem `"123.50"`). Créditos de IA são inteiros.
3. **Três paginações diferentes** (cursor, página, offset) e algumas listas sem paginação (faturas, membros, contas).
   Seleção "todos do filtro" na SPA carrega tudo e faz uma chamada por item; no iOS, limitar ou mostrar progresso.
4. **Arquivos**: PDFs (faturas, boletos, cálculos, demonstrativos RGPS, comprovante Efí), CSV (cobranças, extrato) e XLSX
   (fluxo de caixa) devem abrir com `QLPreviewController`/compartilhar. Boletos: ler o cabeçalho
   `X-Boletos-Indisponiveis`. Uploads multipart: `files` (lançamentos), `data`+`files.<i>` (despesas), `file` (logotipo,
   certificado .p12, leituras RGPS, segmentador).
5. **Polling**: IA a cada 2 s em `QUEUED/RUNNING`; RGPS a cada 3 s; leitura RGPS até `done/failed`; sincronização Efí 60 s.
   Considerar pausar em segundo plano e usar push (já existe `POST /me/devices`).
6. **Pix e boleto das cobranças do escritório**: a resposta traz `pix.payload` (copia e cola), `identificationField`
   (linha digitável), `invoiceUrl` e `bankSlipUrl` — oferecer copiar, compartilhar (WhatsApp) e abrir no Safari.
   Essas cobranças são de serviços jurídicos prestados fora do app: pagamento fora da Apple (diretriz 3.1.5,
   **a confirmar** com a revisão).
7. **Créditos de IA e In-App Purchase**: hoje o pacote é bem digital consumido dentro do app e pago com Pix, boleto ou
   **cartão digitado no próprio app** via Asaas. Isso tende a conflitar com a diretriz 3.1.1 da App Store (conteúdo
   digital destravado no app deve usar IAP), salvo enquadramento como venda a organizações (3.1.3(c) Enterprise
   Services) ou regras regionais de pagamento alternativo — **a confirmar** (jurídico/Apple). Opções para a v1 do
   iOS: mostrar saldo, extrato e custo das tarefas, mas **esconder a compra e o pagamento de pedidos em aberto**
   (`canBuy`, `openPurchases`, `packs`) sem link para o site; ou implementar IAP (consumível) com validação no servidor
   — **não existe endpoint de IAP no backend**. O mesmo cuidado vale para o pagamento da assinatura (`/subscription`,
   fora deste inventário).
8. **Permissões na interface**: espelhar `features` e as flags do vínculo do `/auth/me`; tratar 403 `FEATURE_DISABLED` e
   `FORBIDDEN` com estado vazio (como a SPA). Lembrar que administrador sem `canAccessFinancial` não vê o Financeiro nem
   Cobranças.
9. **Credenciamento de provedor e certificado Efí** envolvem chaves de API e arquivo .p12: sugerido deixar só na web na v1.
   O mesmo para Zona de perigo (limpezas irreversíveis), Fluxo de caixa em grade larga e o editor de cálculo com 480 linhas.
10. **Capacidades do provedor** (`capabilities` no resumo e no credenciamento) definem formas de pagamento, parcelamento,
    NFS-e, campos editáveis, multa fixa e Correios; a tela de cobrança deve se montar a partir delas, não por provedor fixo.
11. **Concorrência otimista**: cálculos aceitam `expectedUpdatedAt` (409 `CALCULATION_CHANGED`); anexos de despesa usam o
    `id` hash na remoção (409 `ATTACHMENTS_CHANGED`); emissão de cobrança tem trava de 5 min (409 `CHARGE_IN_PROGRESS`).
12. Rotas `POST /calculations/compute` e `POST /calculations/pdf` permitem simular/gerar PDF sem salvar (útil no iOS,
    mas não usadas pela SPA). Calculadoras e extrator das Utilidades RGPS rodam no navegador (**a confirmar**): no iOS,
    reimplementar localmente.

---

## Resumo

- Financeiro: lançamentos (cursor, filtros por mês/conta/categoria/centro/tipo/situação, baixa, recorrência ×12, anexos,
  transferências), faturas com retenções e PDF, fluxo de caixa anual, contas/categorias/centros e faturamento.
- Honorários/despesas ficam em `/honoraries` e `/expenses` (`honoraries.access` + plano `billing`).
- Cobranças do escritório aos clientes via Asaas ou Efí (`/financial/charges…`), com Pix/boleto/carnê, NFS-e (Asaas),
  lote até 50, sincronização e detalhe (Efí); credenciamento e certificado só para administrador.
- Cálculos: atualização judicial (motor próprio, números como string) e RGPS pela Fábrica de Cálculos (fila, polling,
  leitura de CNIS/PAP etc.); RGPS exige `rgpsCalculations`.
- IA: 7 tarefas via `POST /ai-analyses` + polling de `latest`; bloqueio por segredo de justiça e opt-out do cliente.
- Configurações: escritório, logotipo, usuários (convite, perfis e flags), equipes, tabelas, feriados, sessões e limpezas.
- Papéis: `financial.access` é flag própria (não vem de administrador); `admin.access`/`plan.manage` = administrador.
- Dinheiro sempre string decimal (não centavos); datas só-data como `...T00:00:00.000Z`.
- Três estilos de paginação; erros no envelope `error.code/message/details.fieldErrors`.
- **Créditos de IA são pagos com dinheiro real fora da Apple**: `POST /office/ai-credits/purchase` gera fatura
  `AI_CREDITS` no Asaas da plataforma, paga por Pix, boleto ou cartão digitado no próprio app; créditos entram após o
  webhook de pagamento. Só administradores (`plan.manage`) compram.
- Isso é sensível para a diretriz 3.1.1 (IAP): na v1 do iOS, esconder compra/pagamento ou implementar IAP (sem
  endpoint hoje); enquadramento 3.1.3(c) ou regra regional **a confirmar**.
- Pagamento das cobranças do escritório (serviços jurídicos) fica fora do IAP (3.1.5, a confirmar).
