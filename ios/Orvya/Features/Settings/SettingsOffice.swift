import OrvyaKit
import PhotosUI
import SwiftUI

/// Configurações › Escritório: dados (`GET/PUT /office`), logotipo dos modelos em Word e a zona de perigo.
struct CfgOfficeScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var loader: Loader<OfficeData>?
    @State private var editing: CfgOfficeEdit?
    @State private var logoItem: PhotosPickerItem?
    @State private var logoVersion = 0
    @State private var confirmRemoveLogo = false
    @State private var runner = ActionRunner()
    @State private var danger: CfgDanger?

    enum CfgDanger: String, Identifiable { case financial, account; var id: String { rawValue } }

    private var service: OfficeAdminService { OfficeAdminService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { o in content(o) }
            } else {
                OLoadingView()
            }
        }
        .navigationTitle("Escritório")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = loader?.value.map { CfgOfficeEdit(office: $0) } } label: { IconView(.edit, size: 20) }
                    .disabled(readOnly || loader?.value == nil)
                    .accessibilityLabel("Editar dados do escritório")
                    .accessibilityIdentifier("settings.office.edit")
            }
        }
        .task {
            if loader == nil {
                let svc = service
                loader = Loader { try await svc.office() }
            }
        }
        .onChange(of: logoItem) { _, item in
            guard let item else { return }
            Task { await uploadLogo(item) }
        }
        .sheet(item: $editing) { e in
            CfgOfficeFormSheet(office: e.office) { saved in loader?.set(saved) }
        }
        .confirmationDialog("Remover logotipo", isPresented: $confirmRemoveLogo, titleVisibility: .visible) {
            Button("Remover", role: .destructive) { Task { await removeLogo() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os próximos documentos saem sem o logotipo. Os já gerados não mudam.")
        }
        .sheet(item: $danger) { d in dangerSheet(d) }
    }

    private func content(_ o: OfficeData) -> some View {
        AcctScroll {
            VStack(alignment: .leading, spacing: 4) {
                Text(o.name).font(.oTitle).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
                if let document = o.document?.nilIfBlank {
                    Text(BR.document(document)).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                }
            }
            .oCard()
            OSectionCard("Dados do escritório", icon: .building) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    OInfoRow("Nome", o.name)
                    OInfoRow("CPF/CNPJ", o.document.map { BR.document($0) })
                    OInfoRow("OAB da sociedade", o.oabNumber)
                    OInfoRow("CCM", o.ccm)
                    OInfoRow("E-mail", o.email, icon: .envelope, copyable: true)
                    OInfoRow("Telefone", o.phone.map { BR.phone($0) }, icon: .phone)
                    OInfoRow("Site", o.website, icon: .globe)
                    OInfoRow("Endereço", o.address?.summary, icon: .mapMarkerAlt)
                    OInfoRow("Áreas de atuação", (o.practiceAreas ?? []).joined(separator: ", "))
                    if let s = o.deadlineRecessSuspension {
                        OInfoRow("Prazos no fim do ano", s ? "Suspensos de 20/12 a 20/01 (CPC, art. 220)" : "Correm normalmente")
                    }
                }
            }
            if let hasLogo = o.hasLogo { logoCard(hasLogo: hasLogo) }
            dangerCard
        }
        .refreshable { await loader?.load() }
    }

    private func logoCard(hasLogo: Bool) -> some View {
        OSectionCard("Logotipo", icon: .fileImage) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                HStack {
                    Spacer()
                    if hasLogo {
                        let svc = service
                        AcctRemoteImage(version: logoVersion, fetch: { try await svc.logo() }, fill: false) { ProgressView() }
                            .frame(maxHeight: 96)
                            .padding(OSpace.sm)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
                            .accessibilityLabel("Logotipo do escritório")
                    } else {
                        IconView(.fileImage, size: 32).foregroundStyle(Color.oTextSubtle).accessibilityLabel("Sem logotipo")
                    }
                    Spacer()
                }
                HStack(spacing: OSpace.sm) {
                    PhotosPicker(selection: $logoItem, matching: .images) {
                        HStack(spacing: 6) {
                            IconView(.upload, size: 16)
                            Text(hasLogo ? "Trocar logotipo" : "Enviar logotipo")
                        }
                    }
                    .buttonStyle(.o(.secondary, size: .small))
                    .disabled(readOnly || runner.isRunning)
                    if hasLogo {
                        OButton("Remover", variant: .dangerGhost, size: .small) { confirmRemoveLogo = true }
                            .disabled(readOnly || runner.isRunning)
                    }
                }
                AcctFootnote("Entra no lugar de ${Logo_escritório} nos modelos em Word. PNG, JPG ou GIF de até 1 MB.")
            }
        }
    }

    private var dangerCard: some View {
        OSectionCard("Zona de perigo", icon: .exclamationTriangle) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                dangerRow(title: "Limpar dados do financeiro",
                          detail: "Exclui lançamentos, transferências e faturas. Contas e categorias ficam.") { danger = .financial }
                ODivider()
                dangerRow(title: "Limpar toda a conta",
                          detail: "Exclui processos, contatos, atividades, documentos e financeiro. Usuários e configurações ficam.") { danger = .account }
            }
        }
    }

    private func dangerRow(title: String, detail: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text(detail).font(.oSubheadline).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
            OButton(title, icon: .trashAlt, variant: .danger, size: .small, action: action)
                .disabled(readOnly || runner.isRunning)
        }
    }

    @ViewBuilder
    private func dangerSheet(_ d: CfgDanger) -> some View {
        let svc = service
        switch d {
        case .financial:
            AcctTypeToConfirmSheet(title: "Limpar dados do financeiro", message: "Esta ação é irreversível e será registrada na auditoria.",
                                   warning: "Todos os lançamentos, transferências e faturas serão excluídos.", expected: "LIMPAR",
                                   confirmLabel: "Limpar dados") {
                let ok = await runner.acctPerform(toasts, success: "Os dados do financeiro foram removidos.") { _ in _ = try await svc.cleanupFinancial() }
                if ok { ChangeFeed.shared.bump(.financial) }
            }
        case .account:
            let name = loader?.value?.name ?? ""
            AcctTypeToConfirmSheet(title: "Limpeza de conta",
                                   message: "Todas as informações do escritório serão excluídas definitivamente. Esta ação é irreversível e será registrada na auditoria.",
                                   warning: "Recomendamos exportar seus dados antes de continuar.", expected: name,
                                   confirmLabel: "Excluir todas as informações") {
                let ok = await runner.acctPerform(toasts, success: "A limpeza da conta foi concluída.") { _ in _ = try await svc.cleanupAccount(officeName: name) }
                if ok {
                    for kind in [ChangeFeed.Kind.matters, .contacts, .activities, .documents, .financial, .consultations] {
                        ChangeFeed.shared.bump(kind)
                    }
                }
            }
        }
    }

    private func uploadLogo(_ item: PhotosPickerItem) async {
        defer { logoItem = nil }
        guard let data = await AcctImagePrep.jpeg(from: item, maxBytes: 1024 * 1024, maxSide: 1200) else {
            toasts.error("Escolha uma imagem PNG, JPG ou GIF de até 1 MB.")
            return
        }
        let svc = service
        let ok = await runner.acctPerform(toasts, success: "Logotipo atualizado.") { _ in
            try await svc.uploadLogo(data: data, fileName: "logotipo.jpg", mimeType: "image/jpeg")
        }
        if ok {
            logoVersion += 1
            await loader?.load()
        }
    }

    private func removeLogo() async {
        let svc = service
        let ok = await runner.acctPerform(toasts, success: "Logotipo removido.") { _ in try await svc.removeLogo() }
        if ok { await loader?.load() }
    }
}

/// Escritório aberto no formulário de edição.
struct CfgOfficeEdit: Identifiable {
    let office: OfficeData
    var id: String { office.id }
}

/// Editar os dados do escritório (`PUT /office`), com o endereço pela ViaCEP.
private struct CfgOfficeFormSheet: View {
    let office: OfficeData
    let onSaved: (OfficeData) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var document = ""
    @State private var oab = ""
    @State private var ccm = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var website = ""
    @State private var areas = ""
    @State private var suspension = true
    @State private var zip = ""
    @State private var street = ""
    @State private var number = ""
    @State private var district = ""
    @State private var complement = ""
    @State private var city = ""
    @State private var state = ""
    @State private var country = "Brasil"
    @State private var runner = ActionRunner()
    @State private var loaded = false

    var body: some View {
        OFormSheet("Editar escritório", isSaving: runner.isRunning, canConfirm: name.trimmingCharacters(in: .whitespaces).count >= 2,
                   error: generalError, onConfirm: { Task { await save() } }) {
            OFormSection("Dados") {
                OTextField("Nome", text: $name, required: true, error: runner.message(for: "name"), identifier: "settings.office.name")
                OTextField("CPF/CNPJ", text: $document, error: runner.message(for: "document"), keyboard: .numberPad)
                OTextField("OAB da sociedade", text: $oab, error: runner.message(for: "oabNumber"))
                OTextField("CCM", text: $ccm, error: runner.message(for: "ccm"))
                OTextField("Telefone", text: $phone, error: runner.message(for: "phone"), keyboard: .phonePad, contentType: .telephoneNumber)
                OTextField("E-mail", text: $email, error: runner.message(for: "email"), keyboard: .emailAddress, contentType: .emailAddress,
                           autocapitalization: .never)
                OTextField("Site", text: $website, error: runner.message(for: "website"), keyboard: .URL, contentType: .URL, autocapitalization: .never)
                OTextField("Áreas de atuação", text: $areas, help: "Separadas por vírgula.")
                if office.deadlineRecessSuspension != nil {
                    OToggleRow("Suspender prazos de 20/12 a 20/01", subtitle: "CPC, art. 220", isOn: $suspension)
                }
            }
            OFormSection("Endereço") {
                OTextField("CEP", text: $zip, error: runner.message(for: "address.zipCode"), keyboard: .numberPad, contentType: .postalCode)
                    .onChange(of: zip) { _, cep in Task { await fillCep(cep) } }
                OTextField("Rua", text: $street, error: runner.message(for: "address.street"))
                HStack(alignment: .top, spacing: OSpace.md) {
                    OTextField("Número", text: $number, error: runner.message(for: "address.number"))
                    OTextField("Complemento", text: $complement, error: runner.message(for: "address.complement"))
                }
                OTextField("Bairro", text: $district, error: runner.message(for: "address.district"))
                HStack(alignment: .top, spacing: OSpace.md) {
                    OTextField("Cidade", text: $city, error: runner.message(for: "address.city"))
                    OSelectField("Estado", selection: $state, options: AcctUF.options, error: runner.message(for: "address.state"), placeholder: "UF")
                        .frame(width: 110)
                }
                OTextField("País", text: $country, error: runner.message(for: "address.country"))
            }
        }
        .onAppear(perform: fill)
    }

    private var generalError: String? {
        guard let e = runner.error, e.fieldMessages.isEmpty else { return nil }
        return e.userMessage
    }

    private func fill() {
        guard !loaded else { return }
        loaded = true
        name = office.name
        document = office.document.map { BR.document($0) } ?? ""
        oab = office.oabNumber ?? ""
        ccm = office.ccm ?? ""
        phone = office.phone ?? ""
        email = office.email ?? ""
        website = office.website ?? ""
        areas = (office.practiceAreas ?? []).joined(separator: ", ")
        suspension = office.deadlineRecessSuspension ?? true
        let a = office.address
        zip = a?.zipCode ?? ""
        street = a?.street ?? ""
        number = a?.number ?? ""
        district = a?.district ?? ""
        complement = a?.complement ?? ""
        city = a?.city ?? ""
        state = a?.state ?? ""
        country = a?.country?.nilIfBlank ?? "Brasil"
    }

    private func fillCep(_ cep: String) async {
        guard let r = await AcctViaCep.lookup(cep), zip.filter(\.isNumber) == cep.filter(\.isNumber) else { return }
        if street.nilIfBlank == nil { street = r.street }
        if district.nilIfBlank == nil { district = r.district }
        if city.nilIfBlank == nil { city = r.city }
        if state.nilIfBlank == nil { state = r.state }
    }

    private func save() async {
        let hasAddress = [zip, street, number, district, complement, city, state].contains { $0.nilIfBlank != nil }
        let address = OfficeAddress(type: "BUSINESS", zipCode: zip.nilIfBlank, street: street.nilIfBlank, number: number.nilIfBlank,
                                    district: district.nilIfBlank, complement: complement.nilIfBlank, city: city.nilIfBlank,
                                    state: state.nilIfBlank, country: country.nilIfBlank ?? "Brasil")
        let input = OfficeUpdate(name: name.trimmingCharacters(in: .whitespaces), document: document.filter(\.isNumber).nilIfBlank,
                                 oabNumber: oab.nilIfBlank, ccm: ccm.nilIfBlank, email: email.nilIfBlank, phone: phone.nilIfBlank,
                                 website: website.nilIfBlank, address: hasAddress ? address : nil,
                                 practiceAreas: OfficeUpdate.areas(from: areas),
                                 deadlineRecessSuspension: office.deadlineRecessSuspension == nil ? nil : suspension)
        let svc = OfficeAdminService(client: session.client)
        var saved: OfficeData?
        let ok = await runner.run { _ in saved = try await svc.updateOffice(input) }
        if ok, let saved {
            toasts.success("Dados do escritório atualizados.")
            onSaved(saved)
            ChangeFeed.shared.bump(.settings)
            await session.refresh()
            dismiss()
        }
    }
}
