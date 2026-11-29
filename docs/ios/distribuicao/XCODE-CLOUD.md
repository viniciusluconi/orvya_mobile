# Envio ao TestFlight pelo Xcode Cloud

O Xcode Cloud, da própria Apple, compila, assina e envia o app ao TestFlight. O Apple Developer Program inclui 25 horas de compilação por mês. O código é lido do repositório no GitHub sem consumir minutos do GitHub Actions. A assinatura é gerenciada pela Apple na nuvem, sem certificado `.p12` nem perfil guardado em segredo.

## O que já está pronto no repositório

- `ios/Orvya.xcodeproj` versionado, gerado pelo `project.yml` com o XcodeGen 2.49.0. Ele usa assinatura automática da equipe `X23B5MZ5FB` e tem o esquema compartilhado `Orvya`.
- `ios/ci_scripts/ci_post_clone.sh`: no Xcode Cloud, regenera o projeto pelo `project.yml` (XcodeGen fixado em `ios/.xcodegen-version`).
- `ios/ci_scripts/ci_pre_xcodebuild.sh`: no archive, o número do build passa a ser o do Xcode Cloud (`CI_BUILD_NUMBER`). A versão vem de `ios/Config/Base.xcconfig` (`MARKETING_VERSION`).
- O App ID `net.orvya.ios` já tem Push Notifications, In-App Purchase e Sign in with Apple.
- O workflow "iOS release" do GitHub continua como alternativa manual, sem disparo por tag.

Depois de criar, mover ou apagar arquivos do app, regenere e versione o projeto: `ios/scripts/xcodeproj.sh`. O script roda no servidor Linux, com Docker.

## Passo único no Mac (cerca de 10 minutos)

A Apple só permite criar o primeiro workflow pelo Xcode, e a API do App Store Connect não cria o produto do Xcode Cloud. Depois do primeiro build, os workflows podem ser editados no App Store Connect, pelo navegador, ou pela API.

1. Num Mac com o Xcode 26, entre em Xcode › Settings › Accounts com um ID Apple Admin ou App Manager da equipe Orvya Digital Ltda (`X23B5MZ5FB`).
2. Clone o repositório e abra `ios/Orvya.xcodeproj`. Use o branch `feat/ios-app`, ou o `main` depois do merge.
3. Abra o navegador de relatórios (⌘9), aba **Cloud**, e clique em **Get Started**. Também dá para usar Integrate › Create Workflow.
4. Produto: **Orvya**. Escolha o app que já existe no App Store Connect (ID `6840423268`, bundle `net.orvya.ios`).
5. Edite o workflow:
   - **Nome:** `TestFlight`.
   - **Start Conditions:** apague "Branch Changes" e adicione **Tag Changes** com o prefixo `ios-v`. A alternativa é "Manual Start".
   - **Environment:** Xcode 26 (Latest Release) e macOS (Latest).
   - **Actions:** Archive, plataforma iOS, esquema `Orvya`, Deployment Preparation **TestFlight (Internal Testing Only)**.
   - **Post-Actions:** TestFlight Internal Testing, grupo **Orvya Interno**.
6. Quando o Xcode pedir acesso ao código, autorize o GitHub. O App Store Connect abre no navegador para instalar o app "Xcode Cloud" no repositório `viniciusluconi/orvya`; marque só esse repositório.
7. Clique em **Start Build** e escolha o branch `feat/ios-app`.

Se não houver um Mac à mão, há duas saídas. Uma é usar um Mac emprestado só para esses passos. A outra é alugar um Mac na nuvem por hora, por exemplo no MacinCloud. Depois disso, o Mac não é mais necessário.

## Uso no dia a dia

- **Nova versão:** suba `MARKETING_VERSION` em `ios/Config/Base.xcconfig`, faça o commit e crie a tag `ios-v<versão>`, por exemplo `git tag -a ios-v1.0.3 -m "Orvya para iPhone 1.0.3" && git push origin ios-v1.0.3`. O Xcode Cloud gera o build e o publica no grupo "Orvya Interno".
- **Acompanhar:** App Store Connect › Apps › Orvya › Xcode Cloud, ou a API (`/v1/ciBuildRuns`).
- **Revisão da App Store:** continua manual, só com autorização do dono.
