import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Documentos e modelos contra o backend real (seed: links, documentos padrão e modelos HTML "…PF/PJ" no Silva).
final class DocumentsIntegrationTests: XCTestCase {
    private static let pdfBytes = Data("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n".utf8)

    private func someClientId(_ client: APIClient) async throws -> String {
        var f = ContactFilters()
        f.isClient = .client
        let page = try await ContactsService(client: client).list(f, limit: 1)
        return try XCTUnwrap(page.items.first?.id)
    }

    func testFilesUploadDownloadEditReplaceBatchDelete() async throws {
        let s = try await IT.login(.coordinator)
        let svc = DocumentsService(client: s.client)
        let clientId = try await someClientId(s.client)
        let description = "Documento \(IT.uniqueSuffix())"
        let text = Data("conteúdo de teste do app iOS".utf8)

        await XCTAssertAPIError(try await svc.upload(files: [], description: description), status: 422)
        let created = try await svc.upload(files: [DocumentUploadFile(data: Self.pdfBytes, fileName: "teste.pdf"),
                                                   DocumentUploadFile(data: text, fileName: "nota.txt")],
                                           description: description, links: DocumentLinks(contactId: clientId))
        XCTAssertEqual(created.count, 2)
        XCTAssertTrue(created.allSatisfy { $0.kind == "FILE" && $0.canEdit && $0.contact?.id == clientId && $0.responsibleId == s.me.user.id })
        let pdf = try XCTUnwrap(created.first { $0.fileName == "teste.pdf" })
        let txt = try XCTUnwrap(created.first { $0.fileName == "nota.txt" })
        XCTAssertTrue(pdf.isPDF)

        var search = DocumentFilters()
        search.q = description
        search.contactId = clientId
        search.kind = "FILE"
        let found = try await svc.list(search)
        XCTAssertEqual(Set(found.items.map(\.id)), Set(created.map(\.id)))
        var created1 = DocumentFilters()
        created1.q = description
        created1.period = .created
        created1.from = LocalDate(Date(), timeZone: .saoPaulo)
        created1.to = LocalDate(Date(), timeZone: .saoPaulo)
        let today = try await svc.list(created1)
        XCTAssertEqual(today.items.count, 2)

        let downloaded = try await svc.file(for: txt)
        XCTAssertEqual(downloaded.data, text)
        XCTAssertEqual(downloaded.fileName, "nota.txt")
        let pdfFile = try await svc.download(pdf.id)
        XCTAssertTrue(pdfFile.isPDF)

        let consultation = try await ConsultationsService(client: s.client).create(
            ConsultationInput(clientIds: [clientId], subject: "Vínculo \(description)", noteHtml: "<p>Vínculo do documento</p>"))
        let edited = try await svc.update(txt.id, DocumentUpdate(description: description + " editado",
                                                                 links: DocumentLinks(consultationId: consultation.id, contactId: nil)))
        XCTAssertEqual(edited.description, description + " editado")
        XCTAssertEqual(edited.consultation?.id, consultation.id)
        XCTAssertNil(edited.contact, "null desvincula a pessoa")
        await XCTAssertAPIError(try await svc.update(txt.id, DocumentUpdate(description: "")), status: 422)

        let replaced = try await svc.replaceFile(txt.id, file: DocumentUploadFile(data: Self.pdfBytes, fileName: "substituto.pdf"),
                                                 patch: DocumentUpdate(description: description + " substituído"))
        XCTAssertEqual(replaced.fileName, "substituto.pdf")
        XCTAssertEqual(replaced.consultation?.id, consultation.id, "campos ausentes mantêm os vínculos")
        let again = try await svc.download(txt.id)
        XCTAssertTrue(again.isPDF)

        let shared = try await svc.batch(ids: [pdf.id, txt.id], action: .share)
        XCTAssertEqual(Set(shared.updated), [pdf.id, txt.id])
        let sharedDoc = try await svc.get(pdf.id)
        XCTAssertTrue(sharedDoc.shareWithClient)
        _ = try await svc.batch(ids: [pdf.id], action: .unshare)
        let hiddenDoc = try await svc.get(pdf.id)
        XCTAssertFalse(hiddenDoc.shareWithClient)
        let members = try await LookupService(client: s.client).members()
        let other = try XCTUnwrap(members.first { $0.userId != s.me.user.id && ($0.status == nil || $0.status == "ACTIVE") })
        let moved = try await svc.batch(ids: [pdf.id], action: .responsible, responsibleId: other.userId)
        XCTAssertEqual(moved.updated, [pdf.id])
        let movedDoc = try await svc.get(pdf.id)
        XCTAssertEqual(movedDoc.responsibleId, other.userId)
        await XCTAssertAPIError(try await svc.batch(ids: [pdf.id], action: .responsible), status: 422)

        let removed = try await svc.batchAll(ids: [pdf.id, txt.id], action: .delete)
        XCTAssertEqual(Set(removed.updated), [pdf.id, txt.id])
        await XCTAssertAPIError(try await svc.get(pdf.id), status: 404)
        await XCTAssertAPIError(try await svc.download(txt.id), status: 404)
        try await ConsultationsService(client: s.client).delete(consultation.id)
    }

    func testLinkDocument() async throws {
        let s = try await IT.login(.coordinator)
        let svc = DocumentsService(client: s.client)
        let description = "Link \(IT.uniqueSuffix())"
        await XCTAssertAPIError(try await svc.createLink(DocumentLinkInput(url: "javascript:alert(1)", description: description)), status: 422)
        let link = try await svc.createLink(DocumentLinkInput(url: "exemplo.com.br/pasta", description: description))
        XCTAssertEqual(link.kind, "LINK")
        XCTAssertEqual(link.url, "https://exemplo.com.br/pasta")
        XCTAssertEqual(link.linkURL?.host, "exemplo.com.br")
        let changed = try await svc.update(link.id, DocumentUpdate(url: "https://exemplo.com.br/outra"))
        XCTAssertEqual(changed.url, "https://exemplo.com.br/outra")
        await XCTAssertAPIError(try await svc.replaceFile(link.id, file: DocumentUploadFile(data: Self.pdfBytes, fileName: "x.pdf")), status: 422, code: "DOCUMENT_IS_LINK")
        await XCTAssertAPIError(try await svc.export(link.id), status: 422, code: "DOCUMENT_NOT_STANDARD")
        try await svc.delete(link.id)
        await XCTAssertAPIError(try await svc.get(link.id), status: 404)
    }

    func testTemplatesRenderStandardDocumentAndGenerateDocx() async throws {
        let s = try await IT.login(.coordinator)
        let svc = DocumentsService(client: s.client)
        let clientId = try await someClientId(s.client)
        let templates = try await svc.templates()
        let html = try XCTUnwrap(templates.first { !$0.isDocx }, "o seed cria modelos HTML")
        let variables = try await svc.templateVariables()
        XCTAssertTrue(variables.contains { $0.items.contains { $0.key == "cliente.nome" } })
        let docxVars = try await svc.docxVariables()
        XCTAssertFalse(docxVars.isEmpty)
        _ = try await svc.capabilities()
        let one = try await svc.template(html.id)
        XCTAssertEqual(one.title, html.title)

        let rendered = try await svc.render(templateId: html.id, matterId: nil, consultationId: nil, clientId: clientId)
        XCTAssertFalse(rendered.contentHtml.isEmpty)
        XCTAssertFalse(rendered.contentHtml.contains("{{cliente.nome}}"), "variáveis preenchidas")

        let title = "Padrão \(IT.uniqueSuffix())"
        let standard = try await svc.createFromTemplate(DocumentFromTemplateInput(templateId: html.id, clientId: clientId, title: title, contentHtml: rendered.contentHtml))
        XCTAssertEqual(standard.kind, "STANDARD")
        XCTAssertTrue(standard.isStandardHTML)
        XCTAssertEqual(standard.template?.id, html.id)
        XCTAssertEqual(standard.contact?.id, clientId)
        let detail = try await svc.get(standard.id)
        XCTAssertNotNil(detail.contentHtml)
        let exported = try await svc.export(standard.id, format: "pdf", fallbackName: title)
        XCTAssertTrue(exported.isPDF)
        let word = try await svc.export(standard.id, format: "docx", fallbackName: title)
        XCTAssertEqual(word.data.prefix(2), Data("PK".utf8))

        let input = DocumentGenerateInput(templateId: html.id, title: "Gerado \(IT.uniqueSuffix())", contactId: clientId, responsibleId: s.me.user.id, format: .docx)
        let preview = try await svc.previewTitle(input)
        XCTAssertFalse(preview.isEmpty)
        let generated = try await svc.generate(input)
        XCTAssertEqual(generated.kind, "STANDARD")
        XCTAssertTrue(generated.fileName?.hasSuffix(".docx") == true, generated.fileName ?? "")
        let file = try await svc.file(for: generated)
        XCTAssertEqual(file.data.prefix(2), Data("PK".utf8))
        await XCTAssertAPIError(try await svc.export(generated.id, format: "pdf"), status: 422, code: "FORMAT_UNAVAILABLE")

        let template = try await svc.downloadTemplate(html.id)
        XCTAssertEqual(template.data.prefix(2), Data("PK".utf8))

        _ = try await svc.batchAll(ids: [standard.id, generated.id], action: .delete)
    }

    func testTemplateAdministrationIsAdminOnly() async throws {
        let admin = try await IT.login(.coordinator)
        let svc = DocumentsService(client: admin.client)
        let before = try await svc.templates()
        let source = try XCTUnwrap(before.first { !$0.isDocx })
        let copy = try await svc.duplicateTemplate(source.id)
        XCTAssertTrue(copy.title.hasSuffix("(cópia)"))
        let renamed = try await svc.saveHTMLTemplate(id: copy.id, title: copy.title + " iOS", contentHtml: "<p>{{cliente.nome}}</p>")
        XCTAssertEqual(renamed.title, copy.title + " iOS")

        let ids = try await svc.templates().map(\.id)
        try await svc.reorderTemplates(Array(ids.reversed()))
        let reordered = try await svc.templates()
        XCTAssertEqual(reordered.map(\.id), Array(ids.reversed()))
        try await svc.reorderTemplates(ids)
        await XCTAssertAPIError(try await svc.reorderTemplates(Array(ids.dropFirst())), status: 422)
        await XCTAssertAPIError(try await svc.inspectDocx(DocumentUploadFile(data: Data("x".utf8), fileName: "nao-e-word.txt")), status: 422)

        let collaborator = DocumentsService(client: try await IT.login(.collaborator).client)
        let visible = try await collaborator.templates()
        XCTAssertTrue(visible.contains { $0.id == copy.id }, "todos veem os modelos")
        await XCTAssertAPIError(try await collaborator.duplicateTemplate(copy.id), status: 403)
        await XCTAssertAPIError(try await collaborator.deleteTemplate(copy.id), status: 403)
        await XCTAssertAPIError(try await collaborator.reorderTemplates(ids), status: 403)

        try await svc.deleteTemplate(copy.id)
        await XCTAssertAPIError(try await svc.template(copy.id), status: 404)
    }

    func testCollaboratorCannotEditOthersDocuments() async throws {
        let collaborator = try await IT.login(.collaborator)
        let svc = DocumentsService(client: collaborator.client)
        let all = try await svc.all(DocumentFilters(), max: 200)
        let others = try XCTUnwrap(all.first { !$0.canEdit }, "o seed tem documentos de outros responsáveis")
        await XCTAssertAPIError(try await svc.update(others.id, DocumentUpdate(description: "Alterado")), status: 403)
        await XCTAssertAPIError(try await svc.delete(others.id), status: 403)
        let batch = try await svc.batch(ids: [others.id], action: .delete)
        XCTAssertEqual(batch.failed, [others.id], "o lote não aborta; o item fica em falha")
        let stillThere = try await svc.get(others.id)
        XCTAssertEqual(stillThere.id, others.id)

        // Envio próprio: quem cria edita e exclui.
        let mine = try await svc.upload(files: [DocumentUploadFile(data: Self.pdfBytes, fileName: "meu.pdf")], description: "Meu \(IT.uniqueSuffix())")
        let doc = try XCTUnwrap(mine.first)
        XCTAssertTrue(doc.canEdit)
        try await svc.delete(doc.id)
    }

    func testOtherOfficeCannotReachSilvaDocuments() async throws {
        let silva = try await IT.login(.coordinator)
        let page = try await DocumentsService(client: silva.client).list(limit: 1)
        let id = try XCTUnwrap(page.items.first?.id)
        let svc = DocumentsService(client: try await IT.login(.otherOffice).client)
        await XCTAssertAPIError(try await svc.get(id), status: 404)
        await XCTAssertAPIError(try await svc.download(id), status: 404)
        await XCTAssertAPIError(try await svc.update(id, DocumentUpdate(description: "x")), status: 404)
        await XCTAssertAPIError(try await svc.delete(id), status: 404)
        let batch = try await svc.batch(ids: [id], action: .delete)
        XCTAssertEqual(batch.failed, [id])
        var filter = DocumentFilters()
        filter.q = page.items[0].description
        let theirs = try await svc.list(filter)
        XCTAssertFalse(theirs.items.contains { $0.id == id })
    }
}
