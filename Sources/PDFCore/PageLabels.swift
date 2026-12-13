// Copyright (c) 2026 Mattias Holm.
// SPDX-License-Identifier: MIT
import Foundation

/// A labeling range starting at a zero-based physical page index. A nil style
/// uses only the prefix, allowing fixed labels (including an empty label).
/// Prefixes are PDF text strings and preserve Unicode through UTF-16BE.
public struct PDFPageLabel: Equatable, Sendable {
    public enum Style: String, Sendable {
        case decimal = "D", upperRoman = "R", lowerRoman = "r"
        case upperLetters = "A", lowerLetters = "a"
    }
    public var pageIndex: Int
    public var style: Style?
    public var prefix: String?
    public var start: Int
    public init(pageIndex: Int, style: Style? = .decimal, prefix: String? = nil, start: Int = 1) {
        self.pageIndex = pageIndex; self.style = style; self.prefix = prefix; self.start = start
    }
}

public enum PDFPageLabelError: Error, Equatable {
    case invalidPageIndex
    case missingFirstPage
    case invalidRangeOrder
    case invalidStart
}

extension PDFDocument {
    /// Replace the page-label number tree. Pages must already exist, ranges must
    /// be strictly ordered with the first at page zero, and starts must be
    /// positive. Validation is atomic. An empty array removes the label tree.
    public func setPageLabels(_ ranges: [PDFPageLabel]) throws {
        for (index, range) in ranges.enumerated() {
            guard pages.indices.contains(range.pageIndex) else { throw PDFPageLabelError.invalidPageIndex }
            guard range.start > 0 else { throw PDFPageLabelError.invalidStart }
            if index == 0 {
                guard range.pageIndex == 0 else { throw PDFPageLabelError.missingFirstPage }
            } else {
                guard range.pageIndex > ranges[index - 1].pageIndex else { throw PDFPageLabelError.invalidRangeOrder }
            }
        }
        pageLabelRanges = ranges
    }

    func pageLabelObject(writer: PDFWriter) -> Int? {
        guard !pageLabelRanges.isEmpty else { return nil }
        let numbers = pageLabelRanges.flatMap { range -> [PDFObject] in
            var pairs: [(String, PDFObject)] = []
            if let style = range.style {
                pairs += [("S", .name(style.rawValue)), ("St", .integer(range.start))]
            }
            if let prefix = range.prefix {
                var bytes: [UInt8] = [0xFE, 0xFF]
                for unit in prefix.utf16 { bytes += [UInt8(unit >> 8), UInt8(unit & 0xFF)] }
                pairs.append(("P", .hexString(bytes)))
            }
            return [.integer(range.pageIndex), .dict(pairs)]
        }
        return writer.add(.dict([("Nums", .array(numbers))]))
    }
}
