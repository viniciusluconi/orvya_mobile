# Contratos do backend adicionados ou alterados para o app iOS

## Exclusão da própria conta (App Review 5.1.1(v))

Rotas do módulo Me (`backend/app/Modules/Me/AccountDeletionController.php`), com o cookie de sessão e o `X-CSRF-Token`. Valem para a sessão do escritório e a do portal do cliente (`#[AnySession]`), sem escritório obrigatório e também com o escritório em somente leitura. A impersonação recebe 403.

| Rota | Efeito |
| --- | --- |
| `GET /api/v1/me/account-deletion` | `{ mode: "IMMEDIATE" \| "REQUEST" \| "BLOCKED", reasons: [{ code, message, tenantId?, tenantName? }], ownedOffices: [{ id, name }], requiresPassword }` |
| `POST /api/v1/me/account-deletion` com `{ password?, confirmEmail?, reason? }` | 200 `{ status: "DELETED" }` (conta excluída, sessões encerradas, cookie limpo, e-mail `account.deleted`) ou `{ status: "REQUESTED" }` (pedido ao suporte, e-mails `account.deletion.requested` para suporte@orvya.net e para a pessoa). 422 `password`/`confirmEmail` (campo), `LAST_ADMIN`, `LAST_COORDINATOR`, `PLATFORM_ACCOUNT`; 429 depois de 5 tentativas em 10 minutos |

Modos:

- **IMMEDIATE**: não é titular de escritório. A rotina é a mesma do Super Admin (`App\Core\Support\UserDeletion`, extraída de `UsersAdminService::remove`, que passou a usá-la sem mudar o comportamento): os vínculos saem pelo `MemberRemoval`, que passa processos, atividades e demais responsabilidades a um administrador; tokens de senha, equipes e avisos da pessoa são apagados; as sessões e os aparelhos do push saem pelas chaves estrangeiras.
- **REQUEST**: titular (`Tenant.ownerUserId`). O escritório tem dados dos clientes e a assinatura; a exclusão é concluída pelo suporte no Super Admin (exportação, transferência ou encerramento), em até 15 dias, como o e-mail informa. Auditoria `user.self_delete.requested`.
- **BLOCKED**: único administrador ou coordenador ativo de um escritório com outras pessoas (definir outro antes, em Configurações › Usuários) ou conta da equipe da plataforma.

Confirmação: a senha, ou o e-mail da conta para contas sem senha própria (só Google). Auditoria `user.self_delete` com o motivo opcional.

Testes: `backend/tests/Feature/AccountDeletionTest.php` (6 cenários) e a regressão de `SuperadminTest`, `SuperadminAccessTest` e `PushTest`, executados no `review-checks` em 28/11/2026 (38 aprovados; Pint e PHPStan sem erros).

## Contratos existentes usados sem mudança

- Sessão: cookies `orvya_sid` e `orvya_csrf` guardados no Keychain e enviados pelo app no cabeçalho `Cookie`; `X-CSRF-Token` nas mutações; `X-Orvya-Context` com a identidade do `/auth/me`. Nenhum token novo foi criado.
- Push do APNs: `POST/DELETE /me/devices` (`docs/modulos/notificacoes-push.md`).

## Entrar com o Google no app (`POST /auth/google/app/start`, `POST /auth/google/app/token`)

O app usa o cliente OAuth do tipo **iOS** do Google Cloud (bundle `net.orvya.ios`, client ID em `config/orvya.php › google.ios_client_id`, variável opcional `GOOGLE_IOS_CLIENT_ID`). Esse cliente não tem segredo e não depende do secret do cliente da Web.

1. `POST /auth/google/app/start` (público, com CSRF) devolve `{ clientId, nonce }`. O nonce fica no Redis (`google:app:nonce:<sha256>`, 10 minutos). Com o login Google desligado: `422 GOOGLE_DISABLED`.
2. O app abre `accounts.google.com/o/oauth2/v2/auth` numa `ASWebAuthenticationSession`, com o client ID iOS, PKCE S256, `state`, o nonce e o retorno `com.googleusercontent.apps.<id>:/oauth2redirect`. Depois troca o código pelo ID token em `oauth2.googleapis.com/token`, sem segredo.
3. `POST /auth/google/app/token { idToken }` (só entrada; desde 01/12/2026 o app usa `POST /auth/google/app/signup/start`, seção "Cadastro no app", e esta rota fica para as versões antigas): o servidor consome o nonce do token, uso único mesmo com dois envios simultâneos. Depois confere assinatura (JWKS do Google), emissor, audiência e `azp` do cliente iOS, validade e nonce, e entra só em conta já ligada (`googleSub`). Não há cadastro de escritório pelo app. A sessão é aberta com `AuthService::startSession` (método `GOOGLE`, persistente) e a resposta é a mesma do login com senha.
4. Erros: `422 GOOGLE_LOGIN_FAILED` com `details.reason`, um entre `sessao-expirada`, `sem-conta`, `vinculo-necessario`, `desativado`, `email-nao-verificado`, `indisponivel` e `falhou`, e a mensagem igual à da web.

Testes: `GoogleAuthTest::test_app_do_iphone_*`.

## Iniciar sessão com a Apple (`/auth/apple/*`)

Segue o modelo do Google: entra só a conta já ligada ao ID Apple (`User.appleSub`), e um e-mail igual nunca liga as contas sozinho. O vínculo é feito no app, em Meu perfil › Segurança, com a senha atual.

1. `POST /auth/apple/app/start` (público, com CSRF) devolve `{ nonce, clientId }`. O nonce fica no Redis (`apple:app:nonce:<sha256>`, 10 minutos, uso único). Serve para o login e para o vínculo.
2. O app pede o ID Apple (`ASAuthorizationAppleIDProvider`, escopo e-mail) com esse nonce.
3. `POST /auth/apple/app/token { identityToken }`: consome o nonce, confere a assinatura pelas chaves da Apple (`appleid.apple.com/auth/keys`), o emissor, a audiência (`net.orvya.ios`) e a validade, e abre a sessão (método `APPLE`, persistente). Erros: `422 APPLE_LOGIN_FAILED` com `details.reason`, um entre `sem-conta`, `vinculo-necessario`, `sessao-expirada`, `desativado` e `falhou`.
4. `POST /auth/apple/link { identityToken, authorizationCode?, password }`, com sessão do escritório e sem impersonação: confere a senha e o token e liga o ID Apple. As outras sessões são encerradas, como no Google. Um ID Apple de outro usuário dá `409 APPLE_ALREADY_LINKED`.
5. `DELETE /auth/apple/link { password }` desconecta.
6. `/auth/me › user.apple = { email, linkedAt }`. O e-mail pode ser o de retransmissão privada da Apple.

Revogação, exigida pela App Store: com a chave do Sign in with Apple (`APPLE_SIGNIN_KEY_ID` e `APPLE_SIGNIN_KEY_P8`), o vínculo troca o `authorizationCode` pelo refresh token em `/auth/token`. O token fica guardado cifrado em `User.appleRefreshTokenEnc` e é revogado em `/auth/revoke` ao desconectar, ao trocar de ID Apple e ao excluir a conta, seja pelo próprio usuário ou pelo Super Admin. O client secret é um JWT ES256 da equipe `X23B5MZ5FB` para o bundle. Sem a chave, o login funciona e a revogação fica desligada.

Testes: `AppleAuthTest`.

## Cadastro no app: e-mail, Google e Apple (01/12/2026)

O cadastro do escritório voltou ao iPhone por decisão do dono do produto (30/11/2026), com as mesmas formas do web. O app não guarda cookies além da sessão e do CSRF, então a identidade verificada pelo Google ou pela Apple, que o web guarda num cookie cifrado por 30 minutos, volta cifrada no corpo da resposta e o app a devolve na última etapa (`signupToken`, o mesmo conteúdo do cookie, com a mesma validade).

| Rota | Efeito |
| --- | --- |
| `POST /auth/google/app/signup/start { idToken }` | ID token do cliente iOS e nonce de `POST /auth/google/app/start`, conferidos como no login. Conta ligada ao Google: sessão aberta (persistente, como no login do app) e `{ redirectTo }`. Sem conta e com o cadastro aberto: `{ signup: { token, email, name } }`, sem sessão. Com o cadastro fechado: `422 GOOGLE_LOGIN_FAILED` com `reason` `sem-conta`; e-mail já cadastrado sem vínculo: `vinculo-necessario`. |
| `POST /auth/google/app/signup { signupToken, name, phone, officeName?, attribution?, processVolume?, origin? }` | Conclui como o `POST /auth/google/signup` do web: celular obrigatório, escritório criado na hora, sessão persistente, `201 { redirectTo }`. Identidade ausente, vencida ou adulterada: `422 GOOGLE_SIGNUP_EXPIRED`; conta já criada: `409 GOOGLE_ACCOUNT_EXISTS`. |
| `POST /auth/apple/app/signup/start { identityToken, name? }` | Identity token do bundle `net.orvya.ios` e nonce de `POST /auth/apple/app/start`. O app pede o nome à Apple (que só o entrega na primeira autorização) e o envia em `name`. Mesmas respostas do Google, com `APPLE_LOGIN_FAILED` e também `sem-email` (a Apple não informou o e-mail). |
| `POST /auth/apple/app/signup { signupToken, name, phone, ... }` | Conclui como o `POST /auth/apple/signup` do web, com sessão persistente. Erros `APPLE_SIGNUP_EXPIRED` e `APPLE_ACCOUNT_EXISTS`. |
| `POST /auth/signup/verify { token, code, remember? }` | Campo novo e opcional: com `remember: true` (só o app envia), a sessão do cadastro por e-mail é a persistente de 30 dias, como no login do app; sem ele, a de 24 horas do web. |

O app usa a rota de início na folha Entrar (a única das boas-vindas, por decisão do dono do produto para o iPhone): conta ligada entra; sem conta, a última etapa do cadastro abre com o aviso de que ainda não havia conta, como o web faz no login pelo Google. A origem do cadastro vai como `utm_source=ios-app` (`TenantAttribution`).

Implementação no backend: `GoogleAuthService::appSignupStart` e `AppleAuthService::appSignupStart`; a conclusão reaproveita o `signup` de cada serviço com o token no lugar do cookie, e `AuthService::completeProviderOfficeSignup` e `verifySignup` passaram a aceitar a sessão persistente. Esquema novo: `Schemas::appProviderSignup` (o do web mais `signupToken`).

Testes: `GoogleAuthTest::test_app_do_iphone_cadastra_escritorio_com_o_google_e_a_conta_ligada_entra_direto`, `AppleAuthTest::test_app_do_iphone_cadastra_escritorio_com_a_apple_e_a_conta_ligada_entra_direto` e `SignupTest::test_app_do_iphone_pede_a_sessao_longa_ao_confirmar_o_cadastro`, executados no `review-checks` em 01/12/2026 com o restante de `GoogleAuthTest`, `AppleAuthTest` e `SignupTest` (52 aprovados; Pint e PHPStan sem erros). No app: `AuthSignupTests` (OrvyaKit).

## Captain no app (11/12/2026)

O app passou a usar as rotas do Captain que o web já usava (`backend/app/Modules/Captain/routes.php`), sem contrato novo além do aviso das publicações urgentes (abaixo):

| Rota | Uso no app |
| --- | --- |
| `GET /captain/status` | lida a cada troca de conta ou escritório (`CaptainStore`): mostra o emblema do Captain na barra inferior e os botões dos detalhes com `available` e `canUse` (ou com os créditos acabados, `credits.blocked`, para o aviso); desde a 2.6.0 traz `credits {total, used, left, low, blocked}`: avisos de créditos acabando e acabados no chat e o consumo do mês na folha Conversas, para todos |
| `GET /captain/publications/triage?ids=a,b` | urgência, ato, resumo e "prazo sugerido até" na lista de Publicações (numa caixa roxa clara), sem gastar créditos |
| `GET /captain/publications/{id}/triage` | seção Captain da página da publicação (resumo, ato, providência, prazo calculado, pontos de atenção); `CAPTAIN_SECRECY` esconde o Captain |
| `POST /captain/tasks/publications/{id}` | "Resumir e sugerir prazo" quando não há triagem (usa créditos do mês, com confirmação) |
| `POST /captain/tasks/matters/{id}` | "Resumir processo" (usa créditos do mês, com confirmação) |
| `GET /captain/chat/config`, `GET /captain/chat/mentions` | habilidades do `/` (atalhos acima do teclado) e a busca do `@` |
| `GET/PATCH/DELETE /captain/chats[/{id}]` | lista de conversas (fixar, renomear, excluir) e a releitura ao voltar ao app |
| `POST /captain/chat/messages`, `POST /captain/chat/messages/{id}/decide` | resposta em tempo real (SSE: `start`, `text`, `tool`, `tool_done`, `proposal`, `approval`, `done`, `chat` (o título automático da conversa nova, depois do `done`), `error`), lida por `APIClient.lines` (`URLSession.bytes`); o corpo leva `deep: true` com a análise profunda (o "+" do campo, a folha de habilidades ou "/analisar") |

Cuidados: o envio fica bloqueado enquanto a resposta chega; o "Parar" fecha a conexão e o servidor guarda a resposta até ali; queda de conexão não reenvia, relê a conversa; sem internet, a mensagem volta para o campo (sem fila); nada do chat vai para logs; a conversa fica coberta na troca de apps; o app não vende créditos (a 2.6.0 do web também não: o administrador só define um teto de créditos, no web); acabados os do mês, o Captain volta no dia 1º.

Push das publicações urgentes: quando a triagem automática marca urgência `ALTA`, o servidor cria um aviso da categoria Publicações com o `link` `/app/publications/{id}`, que o app já abre; o texto do push não traz o conteúdo da publicação.

O `GET /captain/account` (consumo do escritório em créditos, administradores) não é usado no app desde a 2.6.0: os créditos do mês vêm na situação, para todos.

Testes: `CaptainTests` (OrvyaKit: decodificação, créditos, `deep`, eventos SSE com o `chat`, erro antes da resposta).
