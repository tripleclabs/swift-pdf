// SPDX-License-Identifier: MIT
import Testing
import Foundation
@testable import PDFCore

@Suite("Positioned embedded text")
struct PositionedTextTests {
    @Test
    func advancesAndOffsetsHaveSeparateRoles() {
        let run = EmbeddedGlyphRun(glyphs: [
            .init(operand: [0, 1], advance: .init(x: 8, y: 3), offset: .init(x: 2, y: -1)),
            .init(operand: [0, 2], advance: .init(x: 0, y: 0), offset: .init(x: -4, y: 5))
        ], actualText: "ffi𝄞")
        let page = PDFPage(size: .a4)
        page.draw { context in
            context.setFont(PositionedFont(run: run), size: 12)
            context.show("ignored by fixture", at: .init(x: 10, y: 20))
        }
        let content = String(decoding: page.content, as: UTF8.self)
        #expect(content.contains("1 0 0 1 12 19 Tm\n<0001> Tj"))
        #expect(content.contains("1 0 0 1 14 28 Tm\n<0002> Tj"))
        #expect(run.advance == Point(x: 8, y: 3))
        #expect(content.contains("/Span << /ActualText <FEFF006600660069D834DD1E> >> BDC"))
        #expect(content.hasSuffix("ET\nEMC\n"))
    }

    @Test
    func legacyConformersKeepTheEncodingPath() {
        let page = PDFPage(size: .a4)
        page.draw { context in
            context.setFont(LegacyFont(), size: 12)
            context.show("legacy", at: .init(x: 10, y: 20))
        }
        let content = String(decoding: page.content, as: UTF8.self)
        #expect(content.contains("10 20 Td\n<0001> Tj"))
        #expect(!content.contains("ActualText"))
    }

    @Test
    func emptyRunsDoNotEmitMarkedContent() {
        let page = PDFPage(size: .a4)
        page.draw { context in
            context.setFont(PositionedFont(run: .init(glyphs: [], actualText: "")), size: 12)
            context.show("", at: .zero)
        }
        #expect(page.content.isEmpty)
    }

    @Test
    func outerTextScopeGroupsMarkersAndStyledRunsWithoutDuplicateMappings() {
        let font = PositionedFont(run: .init(glyphs: [.init(operand: [0, 1], advance: .init(x: 8, y: 0))], actualText: "inner"))
        let page = PDFPage(size: .a4)
        page.draw { context in
            context.withActualText("8. styled") { context in
                context.setFont(.helvetica, size: 12)
                context.show("8.", at: .init(x: 10, y: 20))
                context.setFont(font, size: 12)
                context.withActualText("nested") { $0.show("styled", at: .init(x: 30, y: 20)) }
            }
            context.show("inner", at: .init(x: 10, y: 40))
        }
        let content = String(decoding: page.content, as: UTF8.self)
        #expect(content.contains("/ActualText <FEFF0038002E0020007300740079006C00650064>"))
        #expect(content.components(separatedBy: "/ActualText").count - 1 == 2)
        #expect(content.components(separatedBy: "BDC\n").count - 1 == 2)
        #expect(content.components(separatedBy: "EMC\n").count - 1 == 2)
    }

    @Test
    func throwingTextScopeClosesAndRestoresReplacementHandling() {
        enum Stop: Error { case requested }
        let page = PDFPage(size: .a4)
        page.draw { context in
            #expect(throws: Stop.self) {
                try context.withActualText("stopped") { _ in throw Stop.requested }
            }
            context.withActualText("next") { _ in }
        }
        let content = String(decoding: page.content, as: UTF8.self)
        #expect(content.components(separatedBy: "BDC\n").count - 1 == 2)
        #expect(content.components(separatedBy: "EMC\n").count - 1 == 2)
    }
}

private final class LegacyFont: EmbeddedFont {
    let fontKey = "legacy-fixture"
    let usesHexString = true
    func encode(_ text: String, size: Double) -> (operand: [UInt8], width: Double) { ([0, 1], size) }
    func width(of text: String, size: Double) -> Double { size }
    func ascent(forSize size: Double) -> Double { size }
    func buildFontObject(into writer: PDFWriter) -> Int { writer.add(.null) }
}

private final class PositionedFont: EmbeddedFont {
    let fontKey = "positioned-fixture"
    let usesHexString = true
    let run: EmbeddedGlyphRun
    init(run: EmbeddedGlyphRun) { self.run = run }
    func encodeGlyphRun(_ text: String, size: Double) -> EmbeddedGlyphRun? { run }
    func encode(_ text: String, size: Double) -> (operand: [UInt8], width: Double) { ([], run.advance.x) }
    func width(of text: String, size: Double) -> Double { run.advance.x }
    func ascent(forSize size: Double) -> Double { size }
    func buildFontObject(into writer: PDFWriter) -> Int { writer.add(.null) }
}
