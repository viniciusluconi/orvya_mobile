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

## Entrar com o Google no app (`/auth/google/start?app=ios`, `POST /auth/google/app/exchange`)

O retorno do Google na web abre a sessão gravando o cookie no navegador, que o app não compartilha. No app:

1. O app gera um verificador PKCE e abre, numa `ASWebAuthenticationSession`, `GET /api/v1/auth/google/start?purpose=LOGIN&app=ios&challenge=<S256 do verificador>`. Só `LOGIN`; sem `challenge` válido (43 caracteres base64url) o retorno é `orvya://auth/google?erro=falhou`.
2. O estado do fluxo segue no cookie `orvya_oauth` (o `state` ganha o prefixo `app.`, para que o erro de cookie expirado também volte ao app).
3. No retorno, só entra uma conta já ligada ao Google (`googleSub`). Não há cadastro de escritório: o retorno é `erro=sem-conta`, ou `erro=vinculo-necessario` quando o e-mail já tem conta. Com sucesso, o servidor guarda no Redis um código de uso único (`google:app:code:<sha256>`, 2 minutos, com o usuário, o `googleSub` e o desafio) e redireciona para `orvya://auth/google?code=<código>`. Nenhuma sessão é aberta no navegador.
4. `POST /api/v1/auth/google/app/exchange { code, verifier }`, rota pública com CSRF, consome o código, mesmo com duas trocas simultâneas. Depois confere `S256(verifier)` e o vínculo Google e abre a sessão com `AuthService::startSession` (método `GOOGLE`, sessão persistente). A resposta é a mesma do login com senha (`{ redirectTo }` e os cookies). Código inválido, expirado, já usado ou com verificador errado → `422 GOOGLE_CODE_INVALID`.

Testes: `GoogleAuthTest::test_app_do_iphone_*`.
