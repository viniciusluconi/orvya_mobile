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
3. `POST /auth/google/app/token { idToken }`: o servidor consome o nonce do token, uso único mesmo com dois envios simultâneos. Depois confere assinatura (JWKS do Google), emissor, audiência e `azp` do cliente iOS, validade e nonce, e entra só em conta já ligada (`googleSub`). Não há cadastro de escritório pelo app. A sessão é aberta com `AuthService::startSession` (método `GOOGLE`, persistente) e a resposta é a mesma do login com senha.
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
