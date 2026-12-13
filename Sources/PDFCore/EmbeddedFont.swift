// Copyright (c) 2026 Triple C Labs GmbH.
// SPDX-License-Identifier: MIT

/// An encoded glyph with its advance and placement offset, in points.
/// Coordinates use PDF's positive-up coordinate system; offsets do not move
/// the pen used to place the next glyph.
public struct EmbeddedGlyph: Equatable, Sendable {
    public let operand: [UInt8]
    public let advance: Point
    public let offset: Point

    public init(operand: [UInt8], advance: Point, offset: Point = .zero) {
        self.operand = operand
        self.advance = advance
        self.offset = offset
    }
}

/// Encoded glyphs in painting order. `actualText`, when supplied, is the
/// original logical text represented by the entire run, including clusters
/// that cannot be described unambiguously by a glyph-to-Unicode map alone.
public struct EmbeddedGlyphRun: Equatable, Sendable {
    public let glyphs: [EmbeddedGlyph]
    public let actualText: String?
    public var advance: Point {
        Point(x: glyphs.reduce(0) { $0 + $1.advance.x },
              y: glyphs.reduce(0) { $0 + $1.advance.y })
    }

    public init(glyphs: [EmbeddedGlyph], actualText: String? = nil) {
        self.glyphs = glyphs
        self.actualText = actualText
    }
}

/// An embeddable font (e.g. a HarfBuzz-backed TrueType/OpenType face),
/// implemented outside PDFCore so the core stays free of native dependencies.
///
/// The drawing context prefers `encodeGlyphRun` and falls back to `encode`
/// (accumulating the glyphs it uses), and at document finalize the
/// document calls `buildFontObject` to subset and emit the font into the file.
public protocol EmbeddedFont: AnyObject {
    /// Stable identity for per-document resource/object deduplication.
    var fontKey: String { get }

    /// Whether `encode`'s operand is a hex string `<…>` (Type0 glyph ids) rather
    /// than a literal string `(…)`.
    var usesHexString: Bool { get }

    /// Encode `text` into content-stream operand bytes, recording the glyphs
    /// used (for later subsetting), and return the advance width in points.
    func encode(_ text: String, size: Double) -> (operand: [UInt8], width: Double)

    /// Encode positioned glyphs, recording them for embedding. Returning nil
    /// selects the legacy `encode` path, which paints nominal glyph advances.
    func encodeGlyphRun(_ text: String, size: Double) -> EmbeddedGlyphRun?

    /// Advance width of `text` at `size` points, with no side effects.
    func width(of text: String, size: Double) -> Double

    /// Ascent (distance from baseline to top) at `size` points.
    func ascent(forSize size: Double) -> Double

    /// Positive descent (distance from baseline to bottom) at size points.
    func descent(forSize size: Double) -> Double

    /// Subset and emit this font into `writer`, returning the `/Font`
    /// dictionary's object number. Called once per document.
    func buildFontObject(into writer: PDFWriter) -> Int
}

extension EmbeddedFont {
    /// Legacy conformers retain a conservative default.
    public func descent(forSize size: Double) -> Double { size * 0.25 }

    /// Existing font implementations need not implement positioned encoding.
    public func encodeGlyphRun(_ text: String, size: Double) -> EmbeddedGlyphRun? { nil }
}
