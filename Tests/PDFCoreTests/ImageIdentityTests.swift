// SPDX-License-Identifier: MIT
import Testing
@testable import PDFCore

@Suite("Image resource identity")
struct ImageIdentityTests {
    @Test
    func differentTailsDoNotReuseOneImageObject() {
        let prefix = Array(repeating: UInt8(255), count: 64)
        let first = PDFImageData(width: 8, height: 8, bitsPerComponent: 8, colorSpace: .deviceRGB,
            data: prefix + Array(repeating: 0, count: 128))
        let second = PDFImageData(width: 8, height: 8, bitsPerComponent: 8, colorSpace: .deviceRGB,
            data: prefix + Array(repeating: 127, count: 128))
        #expect(first.key != second.key)
        let pdf = PDFDocument()
        let page = pdf.addPage()
        page.draw { context in
            context.draw(first, in: .init(x: 0, y: 0, width: 20, height: 20))
            context.draw(second, in: .init(x: 30, y: 0, width: 20, height: 20))
            context.draw(first, in: .init(x: 60, y: 0, width: 20, height: 20))
        }
        #expect(page.images.count == 2)
    }

    @Test
    func maskAndEncodingMetadataParticipateInIdentity() {
        let first = PDFImageData(width: 1, height: 1, bitsPerComponent: 8, colorSpace: .deviceRGB, data: [1, 2, 3])
        let mask = PDFImageData(width: 1, height: 1, bitsPerComponent: 8, colorSpace: .deviceRGB,
            data: [1, 2, 3], softMask: .init(width: 1, height: 1, data: [128]))
        let filter = PDFImageData(width: 1, height: 1, bitsPerComponent: 8, colorSpace: .deviceRGB,
            data: [1, 2, 3], filter: "DCTDecode")
        #expect(first.key != mask.key)
        #expect(first.key != filter.key)
        #expect(mask.key != filter.key)
    }
}
