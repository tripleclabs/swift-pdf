import Foundation
import Testing
@testable import PDFCore

@Suite("PDF navigation")
struct NavigationTests {
    @Test
    func linksAndNestedUnicodeOutlinesReferenceRealPages() throws {
        let pdf = PDFDocument()
        pdf.addPage(width: 200, height: 300)
        pdf.addPage(width: 200, height: 300)
        let destination = PDFDestination(pageIndex: 1, point: .init(x: 24, y: 270))
        try pdf.addLink(onPage: 0, in: .init(x: 20, y: 240, width: 80, height: 15), target: .destination(destination))
        try pdf.addLink(onPage: 1, in: .init(x: 20, y: 240, width: 80, height: 15), target: .uri("https://example.com/a%20b?q=(x)"))
        try pdf.setOutline([.init(title: "Ångström 😀", destination: .init(pageIndex: 0, point: .init(x: 20, y: 280)),
            children: [.init(title: "Child", destination: destination)]), .init(title: "Sibling", destination: destination)])
        let first = pdf.data()
        #expect(first == pdf.data())
        let text = String(decoding: first, as: UTF8.self)
        #expect(text.components(separatedBy: "/Subtype /Link").count - 1 == 2)
        #expect(text.contains("/Border [0 0 0]"))
        #expect(text.contains("/XYZ 24 270 null"))
        #expect(text.contains("/S /URI /URI (https://example.com/a%20b?q=\\(x\\))"))
        #expect(text.contains("/Title <FEFF00C5006E006700730074007200F6006D0020D83DDE00>"))
        #expect(text.contains("/Type /Outlines") && text.contains("/Count 3"))
        #expect(text.contains("/Prev ") && text.contains("/Next ") && text.contains("/Annots ["))
    }

    @Test
    func invalidNavigationDoesNotMutatePreviouslyValidState() throws {
        let pdf = PDFDocument(); pdf.addPage()
        let destination = PDFDestination(pageIndex: 0, point: .zero)
        let rect = Rectangle(x: 20, y: 20, width: 50, height: 15)
        try pdf.setOutline([.init(title: "Valid", destination: destination)])
        #expect(throws: PDFNavigationError.invalidPageIndex) { try pdf.addLink(onPage: 1, in: rect, target: .uri("https://example.com")) }
        #expect(throws: PDFNavigationError.invalidPageIndex) {
            try pdf.addLink(onPage: 0, in: rect, target: .destination(.init(pageIndex: 1, point: .zero)))
        }
        #expect(throws: PDFNavigationError.invalidCoordinates) {
            try pdf.addLink(onPage: 0, in: .init(x: .nan, y: 20, width: 50, height: 15), target: .destination(destination))
        }
        #expect(throws: PDFNavigationError.invalidCoordinates) {
            try pdf.setOutline([.init(title: "Invalid", destination: .init(pageIndex: 0, point: .init(x: .infinity, y: 20)))])
        }
        #expect(throws: PDFNavigationError.emptyOutlineTitle) { try pdf.setOutline([.init(title: " ", destination: destination)]) }
        #expect(throws: PDFNavigationError.invalidURI) { try pdf.addLink(onPage: 0, in: rect, target: .uri("https://example.com/a b")) }
        #expect(pdf.links.isEmpty && pdf.outline.map(\.title) == ["Valid"])
        try pdf.setOutline([])
        #expect(!String(decoding: pdf.data(), as: UTF8.self).contains("/Outlines"))
    }
}
