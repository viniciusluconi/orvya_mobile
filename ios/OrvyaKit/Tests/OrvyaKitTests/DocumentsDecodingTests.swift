import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas montadas a partir de `DocumentsService::decorate` e `TemplatesService` (list, inspect, render).
final class DocumentsDecodingTests: XCTestCase {
    static let fileJSON = #"{"id":"d1","kind":"FILE","description":"Contrato assinado","url":null,"fileName":"contrato.pdf","mimeType":"application/pdf","sizeBytes":204800,"templateId":null,"template":null,"matterId":"m1","matter":{"id":"m1","title":"Maria Souza x INSS","type":"LAWSUIT"},"consultationId":null,"consultation":null,"contactId":"cm1a","contact":{"id":"cm1a","name":"Maria Souza"},"responsibleId":"u1","createdById":"u1","shareWithClient":true,"canEdit":true,"createdAt":"2026-11-01T12:00:00.000Z","updatedAt":"2026-11-02T12:00:00.000Z"}"#

    static let pageJSON = """
    {"items":[\(fileJSON),
     {"id":"d2","kind":"LINK","description":"Pasta no Drive","url":"drive.example.com/pasta","fileName":null,"mimeType":null,"sizeBytes":null,"templateId":null,"template":null,"matterId":null,"matter":null,"consultationId":"cs1","consultation":{"id":"cs1","subject":"Revisão de contrato"},"contactId":null,"contact":null,"responsibleId":"u2","createdById":"u1","shareWithClient":false,"canEdit":false,"createdAt":"2026-11-01T12:00:00.000Z","updatedAt":"2026-11-01T12:00:00.000Z"},
     {"id":"d3","kind":"STANDARD","description":"Procuração PF — Maria Souza","url":null,"fileName":null,"mimeType":null,"sizeBytes":null,"templateId":"tp1","template":{"id":"tp1","title":"Procuração PF"},"contentHtml":"<p>Outorgante: Maria</p>","matterId":"m1","matter":{"id":"m1","title":"Maria Souza x INSS","type":"LAWSUIT"},"consultationId":null,"consultation":null,"contactId":"cm1a","contact":{"id":"cm1a","name":"Maria Souza"},"responsibleId":"u1","createdById":"u1","shareWithClient":false,"canEdit":true,"createdAt":"2026-11-01T12:00:00.000Z","updatedAt":"2026-11-01T12:00:00.000Z"}
    ],"nextCursor":"eyJvIjoyNX0","total":30}
    """

    func testDecodesKindsAndSubtitles() throws {
        let page = try OrvyaJSON.decoder().decode(Page<DocumentRecord>.self, from: Data(Self.pageJSON.utf8))
        XCTAssertEqual(page.total, 30)
        let file = page.items[0], link = page.items[1], standard = page.items[2]
        XCTAssertTrue(file.isPDF)
        XCTAssertFalse(file.isStandardHTML)
        XCTAssertTrue(file.subtitle.hasPrefix("contrato.pdf · "))
        XCTAssertEqual(file.matter?.title, "Maria Souza x INSS")
        XCTAssertTrue(file.shareWithClient)
        XCTAssertEqual(link.kindLabel, "Link")
        XCTAssertEqual(link.linkURL?.absoluteString, "https://drive.example.com/pasta")
        XCTAssertEqual(link.consultation?.subject, "Revisão de contrato")
        XCTAssertFalse(link.canEdit)
        XCTAssertTrue(standard.isStandardHTML)
        XCTAssertEqual(standard.subtitle, "Modelo: Procuração PF")
        XCTAssertEqual(standard.contentHtml, "<p>Outorgante: Maria</p>")
    }

    func testTemplatesAndHelpers() throws {
        let d = OrvyaJSON.decoder()
        let templates = try d.decode([DocumentTemplate].self, from: Data(#"[{"id":"tp1","tenantId":"t1","title":"Procuração PF","contentHtml":"<p>{{cliente.nome}}</p>","fileName":null,"storageKey":null,"sourceName":null,"customVariables":null,"position":0,"authorId":null,"sizeBytes":null,"createdAt":"2026-10-26T13:00:00.000Z","updatedAt":"2026-10-26T13:00:00.000Z","authorName":"Orvya"},{"id":"tp2","title":"Contrato","contentHtml":"","fileName":"Contrato - ${Nome_pessoa}","storageKey":"tenants/t1/templates/x.docx","sourceName":"contrato.docx","customVariables":[{"name":"Valor_acordado","label":"Valor acordado"}],"position":1,"authorId":"u1","sizeBytes":"10240","authorName":"Carla Mendes"}]"#.utf8))
        XCTAssertFalse(templates[0].isDocx)
        XCTAssertTrue(templates[0].customVariables.isEmpty)
        XCTAssertEqual(templates[0].baseTitle, "Procuração PF")
        XCTAssertFalse(templates[0].hasTitleVariables)
        XCTAssertTrue(templates[1].isDocx)
        XCTAssertTrue(templates[1].hasTitleVariables)
        XCTAssertEqual(templates[1].customVariables.first?.label, "Valor acordado")
        XCTAssertEqual(templates[1].sizeBytes, 10240)

        let vars = try d.decode([DocumentTemplateVariableGroup].self, from: Data(#"[{"group":"Cliente","items":[{"key":"cliente.nome","label":"Nome do cliente"}]}]"#.utf8))
        XCTAssertEqual(vars.first?.items.first?.key, "cliente.nome")
        let docx = try d.decode([DocumentDocxVariableGroup].self, from: Data(#"[{"title":"Escritório e outros","variables":[{"label":"Nome","name":"Nome_escritório"},{"label":"Logo","name":"Logo_escritório","hint":"Imagem do logotipo do escritório"}]}]"#.utf8))
        XCTAssertEqual(docx.first?.variables.first?.token, "${Nome_escritório}")
        let insp = try d.decode(DocumentDocxInspection.self, from: Data(#"{"variables":["Nome_pessoa"],"custom":["Valor_acordado"]}"#.utf8))
        XCTAssertEqual(insp.custom, ["Valor_acordado"])
        let rendered = try d.decode(DocumentRendered.self, from: Data(#"{"templateId":"tp1","title":"Procuração PF","contentHtml":"<p>Maria</p>"}"#.utf8))
        XCTAssertEqual(rendered.contentHtml, "<p>Maria</p>")
        let batch = try d.decode(DocumentBatchResult.self, from: Data(#"{"updated":["d1"],"failed":["d2"]}"#.utf8))
        XCTAssertEqual(batch.failed, ["d2"])
    }

    func testUpdateDistinguishesAbsentFromNull() throws {
        let unlink = DocumentUpdate(description: "Novo", links: DocumentLinks(matterId: nil, consultationId: "cs1", contactId: nil, responsibleId: nil))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(unlink)) as? [String: Any])
        XCTAssertTrue(json["matterId"] is NSNull)
        XCTAssertEqual(json["consultationId"] as? String, "cs1")
        XCTAssertTrue(json["contactId"] is NSNull)
        XCTAssertNil(json["responsibleId"], "responsável só muda quando preenchido")
        let share = try XCTUnwrap(JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(DocumentUpdate(shareWithClient: true))) as? [String: Any])
        XCTAssertEqual(share.count, 1)
        XCTAssertEqual(share["shareWithClient"] as? Bool, true)
        XCTAssertEqual(unlink.multipartFields.first { $0.0 == "matterId" }?.1, "")

        var f = DocumentFilters()
        f.period = .created
        f.from = LocalDate(year: 2026, month: 11, day: 1)
        f.matterId = "m1"
        let q = f.query.items
        XCTAssertEqual(q.first { $0.name == "createdFrom" }?.value, "2026-11-01")
        XCTAssertEqual(q.first { $0.name == "sort" }?.value, "UPDATED_DESC")
        XCTAssertNil(q.first { $0.name == "updatedFrom" })
    }

    func testUploadMultipartAndDownloads() async throws {
        let t = MockTransport()
        t.on("POST", "/documents") { req in
            let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            XCTAssertTrue(body.contains("name=\"files[]\"; filename=\"a.pdf\""), "vários arquivos vão como files[]")
            XCTAssertTrue(body.contains("name=\"files[]\"; filename=\"b.png\""))
            XCTAssertTrue(body.contains("name=\"description\"\r\n\r\nRG e CPF"))
            XCTAssertTrue(body.contains("name=\"contactId\"\r\n\r\ncm1a"))
            XCTAssertFalse(body.contains("name=\"matterId\""))
            return .init(status: 201, body: "[\(Self.fileJSON),\(Self.fileJSON.replacingOccurrences(of: "\"d1\"", with: "\"d9\""))]")
        }
        t.on("GET", "/documents/d3/export") { req in
            XCTAssertEqual(req.url?.query, "format=pdf")
            return .init(status: 200, body: "%PDF-1.7", headers: ["Content-Type": "application/pdf", "Content-Disposition": "attachment; filename*=UTF-8''Procura%C3%A7%C3%A3o.pdf"])
        }
        t.on("POST", "/document-templates/docx") { req in
            let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            XCTAssertTrue(body.contains("name=\"customVariables\"\r\n\r\n[{\"label\":\"Valor\",\"name\":\"Valor_acordado\"}]"))
            return .init(status: 201, body: #"{"id":"tp9","title":"Contrato","customVariables":[{"name":"Valor_acordado","label":"Valor"}],"storageKey":"k.docx"}"#)
        }
        let svc = DocumentsService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c"))))
        let created = try await svc.upload(files: [DocumentUploadFile(data: Data("x".utf8), fileName: "a.pdf"), DocumentUploadFile(data: Data("y".utf8), fileName: "b.png")],
                                           description: " RG e CPF ", links: DocumentLinks(contactId: "cm1a"))
        XCTAssertEqual(created.map(\.id), ["d1", "d9"])
        let page = try OrvyaJSON.decoder().decode(Page<DocumentRecord>.self, from: Data(Self.pageJSON.utf8))
        let pdf = try await svc.file(for: page.items[2])
        XCTAssertEqual(pdf.fileName, "Procuração.pdf")
        let tpl = try await svc.saveDocxTemplate(title: "Contrato", fileName: "Contrato", customVariables: [.init(name: "Valor_acordado", label: "Valor")],
                                                 file: DocumentUploadFile(data: Data("PK".utf8), fileName: "c.docx"))
        XCTAssertTrue(tpl.isDocx)
    }
}
