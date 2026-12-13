// SPDX-License-Identifier: MIT
import Foundation
import PDFCore
import Testing
@testable import PDFFonts

@Suite("Shaped font emission")
struct PositionedFontTests {
    private func font() throws -> TrueTypeFont {
        let url = try #require(Bundle.module.url(forResource: "NotoSerif-Regular", withExtension: "ttf", subdirectory: "Fixtures"))
        return try TrueTypeFont(data: Data(contentsOf: url))
    }

    @Test(arguments: ["AVATAR To WA", "office affinity efficient", "a\u{0301} a\u{0323}\u{0301}"])
    func paintedAdvanceMatchesMeasurement(_ text: String) throws {
        let font = try font()
        let run = try #require(font.encodeGlyphRun(text, size: 25))
        #expect(abs(run.advance.x - font.width(of: text, size: 25)) < 0.000001)
        #expect(run.advance.y == 0)
        #expect(run.actualText == text)
        if text == "AVATAR To WA" { #expect(abs(run.advance.x - 178.025) < 0.000001) }
    }

    @Test
    func combiningMarksRetainTheirPlacementOffset() throws {
        let font = try font()
        let run = try #require(font.encodeGlyphRun("a\u{0323}\u{0301}", size: 25))
        let mark = try #require(run.glyphs.first { $0.offset.x != 0 })
        #expect(abs(mark.offset.x - (-0.9)) < 0.000001)
        #expect(mark.advance == .zero)
    }

    @Test
    func unicodeIncludesLigaturesAndPreservesSourceVariants() throws {
        let font = try font()
        let pdf = PDFDocument()
        let page = pdf.addPage()
        page.draw { context in
            context.setFont(font, size: 25)
            context.show("office", at: .init(x: 72, y: 700))
            // Same glyphs, different logical Unicode sequences, in one font.
            context.show("á", at: .init(x: 72, y: 650))
            context.show("a\u{0301}", at: .init(x: 72, y: 600))
        }
        let content = String(decoding: pdf.data(), as: UTF8.self)
        #expect(content.contains("<006600660069>")) // complete ffi ligature in ToUnicode
        #expect(content.contains("/ActualText <FEFF00E1>"))
        #expect(content.contains("/ActualText <FEFF00610301>"))
    }

    @Test
    func emptyTextHasNoGlyphsOrAdvance() throws {
        let run = try #require(font().encodeGlyphRun("", size: 25))
        #expect(run.glyphs.isEmpty)
        #expect(run.advance == .zero)
    }
}
