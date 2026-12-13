// Copyright (c) 2026 Mattias Holm.
// SPDX-License-Identifier: MIT
import Foundation

/// An explicit destination in this document. Page indices are zero-based;
/// coordinates use PDF user space (points, origin at the bottom left).
public struct PDFDestination: Equatable, Sendable {
    public var pageIndex: Int
    public var point: Point
    public init(pageIndex: Int, point: Point) { self.pageIndex = pageIndex; self.point = point }
}

public enum PDFLinkTarget: Equatable, Sendable {
    /// A percent-encoded ASCII URI, without whitespace/control characters.
    case uri(String)
    case destination(PDFDestination)
}

public struct PDFOutline: Equatable, Sendable {
    public var title: String
    public var destination: PDFDestination
    public var children: [PDFOutline]
    public init(title: String, destination: PDFDestination, children: [PDFOutline] = []) {
        self.title = title; self.destination = destination; self.children = children
    }
}

public enum PDFNavigationError: Error, Equatable {
    case invalidPageIndex
    case invalidCoordinates
    case invalidURI
    case emptyOutlineTitle
}

struct PDFLinkAnnotation {
    let rectangle: Rectangle
    let target: PDFLinkTarget
}

extension PDFDocument {
    /// Adds a borderless Link annotation. Both source and destination pages must
    /// already exist; validation failure does not mutate document navigation.
    public func addLink(onPage pageIndex: Int, in rectangle: Rectangle, target: PDFLinkTarget) throws {
        guard pages.indices.contains(pageIndex) else { throw PDFNavigationError.invalidPageIndex }
        guard [rectangle.x, rectangle.y, rectangle.width, rectangle.height, rectangle.maxX, rectangle.maxY].allSatisfy({ $0.isFinite && abs($0) < 1e10 }),
              rectangle.width > 0, rectangle.height > 0 else { throw PDFNavigationError.invalidCoordinates }
        switch target {
        case .uri(let value):
            guard !value.isEmpty, value.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { throw PDFNavigationError.invalidURI }
        case .destination(let destination): try validate(destination)
        }
        links[pageIndex, default: []].append(.init(rectangle: rectangle, target: target))
    }

    /// Replaces the document outline, expanded by default. Titles are PDF text
    /// strings encoded in UTF-16BE, preserving non-Latin text and surrogate pairs.
    public func setOutline(_ items: [PDFOutline]) throws {
        func check(_ items: [PDFOutline]) throws {
            for item in items {
                guard !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw PDFNavigationError.emptyOutlineTitle
                }
                try validate(item.destination)
                try check(item.children)
            }
        }
        try check(items)
        outline = items
    }

    private func validate(_ destination: PDFDestination) throws {
        guard pages.indices.contains(destination.pageIndex) else { throw PDFNavigationError.invalidPageIndex }
        guard [destination.point.x, destination.point.y].allSatisfy({ $0.isFinite && abs($0) < 1e10 }) else { throw PDFNavigationError.invalidCoordinates }
    }

    func navigationObjects(writer: PDFWriter, pageObjects: [Int]) -> (annotations: [Int: [PDFObject]], outline: Int?) {
        func destination(_ value: PDFDestination) -> PDFObject {
            .array([.reference(pageObjects[value.pageIndex]), .name("XYZ"), .real(value.point.x), .real(value.point.y), .null])
        }
        var annotations: [Int: [PDFObject]] = [:]
        for page in links.keys.sorted() {
            annotations[page] = links[page]!.map { link in
                let rect = link.rectangle
                var pairs: [(String, PDFObject)] = [("Type", .name("Annot")), ("Subtype", .name("Link")),
                    ("Rect", .array([.real(rect.minX), .real(rect.minY), .real(rect.maxX), .real(rect.maxY)])),
                    ("Border", .array([.integer(0), .integer(0), .integer(0)]))]
                switch link.target {
                case .uri(let uri): pairs.append(("A", .dict([("S", .name("URI")), ("URI", .string(uri))])))
                case .destination(let value): pairs.append(("Dest", destination(value)))
                }
                return .reference(writer.add(.dict(pairs)))
            }
        }
        guard !outline.isEmpty else { return (annotations, nil) }
        let root = writer.reserve()
        func descendants(_ items: [PDFOutline]) -> Int { items.reduce(0) { $0 + 1 + descendants($1.children) } }
        func emit(_ items: [PDFOutline], parent: Int) -> [Int] {
            let refs = items.map { _ in writer.reserve() }
            for (index, item) in items.enumerated() {
                var bytes: [UInt8] = [0xFE, 0xFF]
                for unit in item.title.utf16 { bytes += [UInt8(unit >> 8), UInt8(unit & 0xFF)] }
                var pairs: [(String, PDFObject)] = [("Title", .hexString(bytes)), ("Parent", .reference(parent)),
                    ("Dest", destination(item.destination))]
                if index > 0 { pairs.append(("Prev", .reference(refs[index - 1]))) }
                if index + 1 < refs.count { pairs.append(("Next", .reference(refs[index + 1]))) }
                if !item.children.isEmpty {
                    let children = emit(item.children, parent: refs[index])
                    pairs += [("First", .reference(children.first!)), ("Last", .reference(children.last!)),
                        ("Count", .integer(descendants(item.children)))]
                }
                writer.set(refs[index], .dict(pairs))
            }
            return refs
        }
        let children = emit(outline, parent: root)
        writer.set(root, .dict([("Type", .name("Outlines")), ("First", .reference(children.first!)),
            ("Last", .reference(children.last!)), ("Count", .integer(descendants(outline)))]))
        return (annotations, root)
    }
}
