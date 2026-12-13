import Foundation
import Testing
@testable import PDFCore

@Suite("PDF page labels")
struct PageLabelTests {
    @Test
    func rangesEncodeNumberStylesStartsAndUnicodePrefixesDeterministically() throws {
        let pdf = PDFDocument()
        for _ in 0..<4 { pdf.addPage() }
        try pdf.setPageLabels([
            .init(pageIndex: 0, style: .lowerRoman, start: 4),
            .init(pageIndex: 2, prefix: "章 😀-", start: 10)
        ])
        let bytes = pdf.data()
        #expect(bytes == pdf.data())
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(text.contains("/PageLabels "))
        #expect(text.contains("/Nums [0 << /S /r /St 4 >> 2 << /S /D /St 10 /P <FEFF7AE00020D83DDE00002D> >>]"))
        #expect(text.contains("/Count 4"))
    }

    @Test
    func fixedLabelsOmitTheNumberingStyleAndCounter() throws {
        let pdf = PDFDocument(); pdf.addPage(); pdf.addPage()
        try pdf.setPageLabels([.init(pageIndex: 0, style: nil, prefix: "Cover (A)"),
                               .init(pageIndex: 1, style: nil, prefix: "")])
        let text = String(decoding: pdf.data(), as: UTF8.self)
        #expect(text.contains("/Nums [0 << /P <FEFF0043006F0076006500720020002800410029> >> 1 << /P <FEFF> >>]"))
        #expect(!text.contains("/St "))
    }

    @Test(arguments: [PDFPageLabel.Style.decimal, .lowerRoman, .upperRoman, .lowerLetters, .upperLetters])
    func allStandardStylesAreAvailable(_ style: PDFPageLabel.Style) throws {
        let pdf = PDFDocument(); pdf.addPage()
        try pdf.setPageLabels([.init(pageIndex: 0, style: style)])
        #expect(String(decoding: pdf.data(), as: UTF8.self).contains("/S /\(style.rawValue) /St 1"))
    }

    @Test
    func invalidRangesPreservePreviouslyValidLabels() throws {
        let pdf = PDFDocument(); for _ in 0..<3 { pdf.addPage() }
        try pdf.setPageLabels([.init(pageIndex: 0, style: .upperRoman)])
        let before = pdf.data()
        for (ranges, error) in [
            ([PDFPageLabel(pageIndex: -1)], PDFPageLabelError.invalidPageIndex),
            ([.init(pageIndex: 3)], .invalidPageIndex),
            ([.init(pageIndex: 1)], .missingFirstPage),
            ([.init(pageIndex: 0), .init(pageIndex: 0)], .invalidRangeOrder),
            ([.init(pageIndex: 0), .init(pageIndex: 2), .init(pageIndex: 1)], .invalidRangeOrder),
            ([.init(pageIndex: 0, start: 0)], .invalidStart),
            ([.init(pageIndex: 0), .init(pageIndex: 1, start: -1)], .invalidStart)
        ] {
            #expect(throws: error) { try pdf.setPageLabels(ranges) }
            #expect(pdf.data() == before)
        }
        try pdf.setPageLabels([])
        #expect(!String(decoding: pdf.data(), as: UTF8.self).contains("/PageLabels"))
    }

    @Test
    func absentLabelsLeaveTheCatalogUnchangedAndPagesMustExist() throws {
        let pdf = PDFDocument()
        #expect(throws: PDFPageLabelError.invalidPageIndex) { try pdf.setPageLabels([.init(pageIndex: 0)]) }
        try pdf.setPageLabels([])
        pdf.addPage()
        #expect(!String(decoding: pdf.data(), as: UTF8.self).contains("/PageLabels"))
    }
}
