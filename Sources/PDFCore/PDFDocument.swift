// Copyright (c) 2026 Triple C Labs GmbH.
// SPDX-License-Identifier: MIT

import Foundation

/// A PDF document: a mutable accumulator of pages plus metadata, rendered to
/// bytes on demand. The top-level public entry point.
///
/// Not `Sendable` — build a document on a single task, then call `data()`.
public final class PDFDocument {
    /// Document information dictionary.
    public var metadata: PDFMetadata

    /// The pages, in order.
    public private(set) var pages: [PDFPage] = []

    /// Optional stream compressor. When set (e.g. to a `FlateCompressor`),
    /// stream payloads are compressed if that yields smaller output.
    public var compressor: StreamCompressor?

    var links: [Int: [PDFLinkAnnotation]] = [:]
    var outline: [PDFOutline] = []
    var pageLabelRanges: [PDFPageLabel] = []

    public init(metadata: PDFMetadata = PDFMetadata()) {
        self.metadata = metadata
    }

    /// Append a new page of the given size and return it (to draw on later).
    @discardableResult
    public func addPage(size: PDFPageSize = .a4) -> PDFPage {
        let page = PDFPage(size: size)
        pages.append(page)
        return page
    }

    /// Append a new page of the given dimensions (points) and return it.
    @discardableResult
    public func addPage(width: Double, height: Double) -> PDFPage {
        addPage(size: PDFPageSize(width: width, height: height))
    }

    /// Render the document to PDF bytes.
    public func data() -> Data {
        let writer = PDFWriter()

        // Catalog + page tree root are mutually referenced by each page.
        let catalog = writer.reserve()
        let pagesNode = writer.reserve()

        // Build each unique font once per document; pages reference by name.
        var standardFontObjByBase: [String: Int] = [:]
        var embeddedFontObjByKey: [String: Int] = [:]
        func objectNumber(for ref: PDFPage.FontRef) -> Int {
            switch ref {
            case .standard(let font):
                if let n = standardFontObjByBase[font.baseName] { return n }
                let n = writer.add(font.fontDictionary())
                standardFontObjByBase[font.baseName] = n
                return n
            case .embedded(let font):
                if let n = embeddedFontObjByKey[font.fontKey] { return n }
                let n = font.buildFontObject(into: writer)
                embeddedFontObjByKey[font.fontKey] = n
                return n
            }
        }

        // Build each unique image XObject once per document.
        var imageObjByKey: [String: Int] = [:]
        func imageObject(_ image: PDFImageData) -> Int {
            if let n = imageObjByKey[image.key] { return n }
            var dict: [(String, PDFObject)] = [
                ("Type", .name("XObject")),
                ("Subtype", .name("Image")),
                ("Width", .integer(image.width)),
                ("Height", .integer(image.height)),
                ("BitsPerComponent", .integer(image.bitsPerComponent)),
                ("ColorSpace", .name(image.colorSpace.rawValue)),
            ]
            if let mask = image.softMask {
                let maskObj = writer.add(makeStream([
                    ("Type", .name("XObject")),
                    ("Subtype", .name("Image")),
                    ("Width", .integer(mask.width)),
                    ("Height", .integer(mask.height)),
                    ("BitsPerComponent", .integer(8)),
                    ("ColorSpace", .name("DeviceGray")),
                ], mask.data))
                dict.append(("SMask", .reference(maskObj)))
            }
            let obj: Int
            if let filter = image.filter {
                // Already encoded (e.g. JPEG / DCTDecode) — embed as-is.
                obj = writer.add(.streamObject(dict + [("Filter", .name(filter))], image.data))
            } else {
                // Raw samples — let the document compressor (if any) apply Flate.
                obj = writer.add(makeStream(dict, image.data))
            }
            imageObjByKey[image.key] = obj
            return obj
        }

        let pageObjects = pages.map { _ in writer.reserve() }
        let navigation = navigationObjects(writer: writer, pageObjects: pageObjects)
        var kids: [PDFObject] = []
        for (pageIndex, page) in pages.enumerated() {
            let contentObj = writer.add(makeStream([], page.content))

            var resourcePairs: [(String, PDFObject)] = []
            if !page.fonts.isEmpty {
                var fontSubdict: [(String, PDFObject)] = []
                for (name, ref) in page.fonts {
                    fontSubdict.append((name, .reference(objectNumber(for: ref))))
                }
                resourcePairs.append(("Font", .dict(fontSubdict)))
            }
            if !page.images.isEmpty {
                var xobjectSubdict: [(String, PDFObject)] = []
                for (name, image) in page.images {
                    xobjectSubdict.append((name, .reference(imageObject(image))))
                }
                resourcePairs.append(("XObject", .dict(xobjectSubdict)))
            }

            var pagePairs: [(String, PDFObject)] = [
                ("Type", .name("Page")),
                ("Parent", .reference(pagesNode)),
                ("MediaBox", .array([
                    .real(0), .real(0), .real(page.size.width), .real(page.size.height),
                ])),
                ("Resources", .dict(resourcePairs)),
                ("Contents", .reference(contentObj)),
            ]
            if let annotations = navigation.annotations[pageIndex] { pagePairs.append(("Annots", .array(annotations))) }
            writer.set(pageObjects[pageIndex], .dict(pagePairs))
            kids.append(.reference(pageObjects[pageIndex]))
        }

        writer.set(pagesNode, .dict([
            ("Type", .name("Pages")),
            ("Kids", .array(kids)),
            ("Count", .integer(pages.count)),
        ]))
        var catalogPairs: [(String, PDFObject)] = [("Type", .name("Catalog")), ("Pages", .reference(pagesNode))]
        if let outline = navigation.outline { catalogPairs.append(("Outlines", .reference(outline))) }
        if let labels = pageLabelObject(writer: writer) { catalogPairs.append(("PageLabels", .reference(labels))) }
        writer.set(catalog, .dict(catalogPairs))

        var infoRef: Int?
        let infoPairs = metadata.infoDictionaryPairs
        if !infoPairs.isEmpty {
            infoRef = writer.add(.dict(infoPairs))
        }

        return writer.build(rootRef: catalog, infoRef: infoRef)
    }

    /// Build a stream object, applying `compressor` when it produces something
    /// smaller than the raw payload.
    private func makeStream(_ extra: [(String, PDFObject)], _ data: [UInt8]) -> PDFObject {
        if let compressor, let result = compressor.compress(data), result.bytes.count < data.count {
            return .streamObject(extra + [("Filter", .name(result.filter))], result.bytes)
        }
        return .streamObject(extra, data)
    }
}
