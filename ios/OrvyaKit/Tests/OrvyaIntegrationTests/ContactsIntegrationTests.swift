import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Contatos contra o backend real (seed de demonstração: 40 contatos do escritório Silva criados pela coordenadora).
final class ContactsIntegrationTests: XCTestCase {
    private func newInput(_ name: String) -> ContactInput {
        var input = ContactInput()
        input.name = name
        input.isClient = false
        input.phones = [ContactPhone(type: "MOBILE_BUSINESS", number: "(11) 98888-7777")]
        input.emails = [ContactEmail(type: "BUSINESS", address: "\(name.replacingOccurrences(of: " ", with: "."))@exemplo.com.br")]
        input.addresses = [ContactAddress(zipCode: "01310-100", street: "Av. Paulista", number: "1000", district: "Bela Vista", city: "São Paulo", state: "SP")]
        input.documents.cpf = "529.982.247-25"
        input.birthDate = LocalDate(year: 1985, month: 3, day: 10)
        return input
    }

    func testFullFlowCreateReadEditNotificationsBatchDelete() async throws {
        let s = try await IT.login(.coordinator)
        let svc = ContactsService(client: s.client)
        let name = "Contato \(IT.uniqueSuffix())"
        let input = newInput(name)
        let key = UUID().uuidString.lowercased()

        let created = try await svc.create(input, idempotencyKey: key)
        // O servidor padroniza a caixa dos nomes próprios ("ios-it" vira "Ios-it"): compara sem diferenciar.
        XCTAssertEqual(created.name.lowercased(), name.lowercased())
        XCTAssertEqual(created.canEdit, true)
        XCTAssertEqual(created.documents.cpf, "52998224725", "CPF gravado só com dígitos")
        XCTAssertEqual(created.birthDate?.iso, "1985-03-10")
        // Mesma chave e mesmo corpo: o servidor devolve o mesmo contato (nova tentativa sem duplicar).
        let replay = try await svc.create(input, idempotencyKey: key)
        XCTAssertEqual(replay.id, created.id)
        var changed = input
        changed.name = name + " outro"
        await XCTAssertAPIError(try await svc.create(changed, idempotencyKey: key), status: 409, code: "REQUEST_INTENT_CONFLICT")

        var search = ContactFilters()
        search.q = name
        let found = try await svc.list(search)
        XCTAssertEqual(found.items.map(\.id), [created.id])
        XCTAssertEqual(found.total, 1)
        XCTAssertGreaterThanOrEqual(found.totalAll ?? 0, 40)

        var edit = ContactInput(try await svc.get(created.id))
        edit.nickname = "Apelido iOS"
        edit.isClient = true
        edit.phones.append(ContactPhone(type: "WHATSAPP", number: "(11) 97777-6666", carrier: "Vivo"))
        edit.bankAccount = ContactBankAccount(type: "SAVINGS", bank: "001", agency: "1234", account: "5678-9")
        let updated = try await svc.update(created.id, edit)
        XCTAssertEqual(updated.nickname, "Apelido iOS")
        XCTAssertTrue(updated.isClient)
        let detail = try await svc.get(created.id)
        XCTAssertEqual(detail.phones.count, 2)
        XCTAssertEqual(detail.phones.last?.carrier, "Vivo")
        XCTAssertEqual(detail.bankAccount?.typeLabel, "Conta poupança")
        XCTAssertEqual(detail.createdByName, s.me.user.name)

        // Validação do servidor por campo.
        var invalid = edit
        invalid.documents.cpf = "111.111.111-11"
        invalid.emails = [ContactEmail(address: "sem-arroba")]
        do {
            _ = try await svc.update(created.id, invalid)
            XCTFail("CPF e e-mail inválidos deveriam ser recusados")
        } catch let e as APIError {
            XCTAssertEqual(e.status, 422)
            XCTAssertNotNil(e.fieldMessages["documents.cpf"], "\(e.fieldMessages)")
            XCTAssertNotNil(e.fieldMessages["emails.0.address"], "\(e.fieldMessages)")
        }

        let summary = try await svc.summary(created.id)
        XCTAssertEqual(summary.counts.matters, 0)
        XCTAssertEqual(summary.counts.notifications, 0)
        let matters = try await svc.relatedMatters(created.id)
        XCTAssertTrue(matters.isEmpty)
        _ = try await svc.relatedConsultations(created.id)
        _ = try await svc.relatedDocuments(created.id)
        if summary.expenses != nil {
            _ = try await svc.relatedExpenses(created.id)
            _ = try await svc.relatedHonoraries(created.id)
        } else {
            await XCTAssertAPIError(try await svc.relatedExpenses(created.id), status: 403)
        }

        let email = detail.emails[0].address
        let notification = try await svc.addNotification(created.id, type: "MOVEMENTS", email: email.uppercased())
        XCTAssertEqual(notification.email, email)
        XCTAssertEqual(notification.typeLabel, "Andamentos dos processos")
        await XCTAssertAPIError(try await svc.addNotification(created.id, type: "MOVEMENTS", email: email), status: 422)
        var withNotification = ContactFilters()
        withNotification.q = name
        withNotification.notifications = .with
        withNotification.notificationType = "MOVEMENTS"
        let filtered = try await svc.list(withNotification)
        XCTAssertEqual(filtered.items.first?.notificationsCount, 1)
        let list = try await svc.notifications(created.id)
        XCTAssertEqual(list.map(\.id), [notification.id])
        try await svc.removeNotification(created.id, notificationId: notification.id)
        let afterRemove = try await svc.notifications(created.id)
        XCTAssertTrue(afterRemove.isEmpty)

        let toContact = try await svc.batch(ids: [created.id], action: .setContact)
        XCTAssertEqual(toContact.updated, [created.id])
        let reread = try await svc.get(created.id)
        XCTAssertFalse(reread.isClient)

        try await svc.delete(created.id)
        await XCTAssertAPIError(try await svc.get(created.id), status: 404)
    }

    func testMergeImportAndExport() async throws {
        let s = try await IT.login(.coordinator)
        let svc = ContactsService(client: s.client)
        let suffix = IT.uniqueSuffix()
        var a = newInput("Mescla A \(suffix)")
        a.phones = [ContactPhone(number: "(11) 91111-1111")]
        var b = newInput("Mescla B \(suffix)")
        b.phones = [ContactPhone(number: "(11) 92222-2222")]
        b.nickname = "Apelido B"
        b.documents.cpf = nil
        let keep = try await svc.create(a, idempotencyKey: UUID().uuidString)
        let other = try await svc.create(b, idempotencyKey: UUID().uuidString)
        let merged = try await svc.merge(keepId: keep.id, mergeIds: [other.id], fieldChoices: ["name": keep.id, "nickname": other.id])
        XCTAssertEqual(merged.contact.id, keep.id)
        XCTAssertEqual(merged.contact.nickname, "Apelido B")
        XCTAssertEqual(Set(merged.contact.phones.map(\.number)), ["(11) 91111-1111", "(11) 92222-2222"])
        await XCTAssertAPIError(try await svc.get(other.id), status: 404)
        await XCTAssertAPIError(try await svc.merge(keepId: keep.id, mergeIds: [keep.id], fieldChoices: [:]), status: 422)

        // Importação CSV: duas linhas válidas e uma com CPF inválido; o CSV rejeitado volta para correção.
        let csv = "nome;tipo;cliente;cpf_cnpj;email;telefone\nImport Um \(suffix);PF;sim;;um.\(suffix)@exemplo.com.br;(11) 3333-4444\nImport Dois \(suffix);PJ;não;;;\nImport Ruim \(suffix);PF;;123;;\n"
        let result = try await svc.importCSV(Data(csv.utf8), fileName: "contatos.csv")
        XCTAssertEqual(result.created, 2)
        XCTAssertEqual(result.errors.map(\.line), [4])
        XCTAssertTrue(result.rejectedCsv.contains("Import Ruim"))
        await XCTAssertAPIError(try await svc.importCSV(Data("sem cabecalho\n".utf8)), status: 422)

        var imported = ContactFilters()
        imported.q = "Import"
        imported.isClient = .all
        let page = try await svc.list(imported, limit: 200)
        let mine = page.items.filter { $0.name.lowercased().hasSuffix(suffix.lowercased()) }
        XCTAssertEqual(mine.count, 2)
        XCTAssertEqual(mine.first { $0.name.lowercased().hasPrefix("import dois") }?.kind, "COMPANY")
        XCTAssertEqual(mine.first { $0.name.lowercased().hasPrefix("import um") }?.isClient, true)

        var exportFilter = ContactFilters()
        exportFilter.q = suffix
        let xlsx = try await svc.export(exportFilter)
        XCTAssertTrue(xlsx.fileName.hasSuffix(".xlsx"), xlsx.fileName)
        XCTAssertEqual(xlsx.data.prefix(2), Data("PK".utf8), "planilha XLSX (zip)")

        let cleanup = try await svc.batchAll(ids: mine.map(\.id) + [keep.id], action: .delete)
        XCTAssertTrue(cleanup.failed.isEmpty, "\(cleanup.failed)")
    }

    func testContactWithActiveMatterCannotBeDeleted() async throws {
        let s = try await IT.login(.coordinator)
        let svc = ContactsService(client: s.client)
        var clients = ContactFilters()
        clients.isClient = .client
        let page = try await svc.list(clients, limit: 50)
        var target: Contact?
        for c in page.items {
            if try await svc.summary(c.id).counts.activeMatters > 0 { target = c; break }
        }
        let contact = try XCTUnwrap(target, "o seed liga clientes a processos ativos")
        await XCTAssertAPIError(try await svc.delete(contact.id), status: 409, code: "CONTACT_HAS_MATTERS")
        let batch = try await svc.batch(ids: [contact.id], action: .delete)
        XCTAssertEqual(batch.failed.map(\.id), [contact.id], "o lote informa a falha sem abortar")
        let related = try await svc.relatedMatters(contact.id)
        XCTAssertTrue(related.contains { $0.status == "ACTIVE" })
    }

    func testCollaboratorCannotEditOrDeleteOthersContactsButManagesOwn() async throws {
        let collaborator = try await IT.login(.collaborator)
        let svc = ContactsService(client: collaborator.client)
        let page = try await svc.list(limit: 50)
        let others = try XCTUnwrap(page.items.first { $0.canEdit == false }, "contatos do seed são da coordenadora")
        XCTAssertEqual(others.canDelete, false)
        var minimal = ContactInput()
        minimal.name = others.name
        await XCTAssertAPIError(try await svc.update(others.id, minimal), status: 403, code: "FORBIDDEN")
        await XCTAssertAPIError(try await svc.delete(others.id), status: 403, code: "FORBIDDEN")
        let batch = try await svc.batch(ids: [others.id], action: .setClient)
        XCTAssertEqual(batch.failed.map(\.id), [others.id])

        // Sem acesso a honorários: o resumo não traz valores e as abas financeiras são recusadas.
        let summary = try await svc.summary(others.id)
        XCTAssertNil(summary.expenses)
        XCTAssertNil(summary.counts.honoraries)
        await XCTAssertAPIError(try await svc.relatedHonoraries(others.id), status: 403)

        let own = try await svc.create(newInput("Colaborador \(IT.uniqueSuffix())"), idempotencyKey: UUID().uuidString)
        XCTAssertEqual(own.canEdit, true)
        XCTAssertEqual(own.canDelete, true)
        var edit = ContactInput(own)
        edit.nickname = "Meu"
        _ = try await svc.update(own.id, edit)
        try await svc.delete(own.id)
    }

    func testOtherOfficeCannotReachSilvaContacts() async throws {
        let silva = try await IT.login(.coordinator)
        let silvaPage = try await ContactsService(client: silva.client).list(limit: 1)
        let id = try XCTUnwrap(silvaPage.items.first?.id)
        let oliveira = try await IT.login(.otherOffice)
        let svc = ContactsService(client: oliveira.client)
        await XCTAssertAPIError(try await svc.get(id), status: 404)
        await XCTAssertAPIError(try await svc.summary(id), status: 404)
        await XCTAssertAPIError(try await svc.relatedDocuments(id), status: 404)
        await XCTAssertAPIError(try await svc.notifications(id), status: 404)
        var minimal = ContactInput()
        minimal.name = "Invasão"
        await XCTAssertAPIError(try await svc.update(id, minimal), status: 404)
        await XCTAssertAPIError(try await svc.delete(id), status: 404)
        var byId = ContactFilters()
        byId.ids = [id]
        let theirs = try await svc.list(byId)
        XCTAssertTrue(theirs.items.isEmpty)
        let batch = try await svc.batch(ids: [id], action: .delete)
        XCTAssertEqual(batch.failed.map(\.id), [id])
    }
}
