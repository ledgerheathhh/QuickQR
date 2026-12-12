import AppKit
import XCTest

final class QRCodeValidationTests: XCTestCase {
    func testAcceptsBoundaryLength() throws {
        let input = String(repeating: "a", count: QRCode.maximumBytes)
        XCTAssertNoThrow(try QRCode.validate(input))
    }

    func testRejectsEmptyInput() {
        for input in ["", " \n\t", String(repeating: "　", count: 1_000)] {
            XCTAssertThrowsError(try QRCode.validate(input)) { error in
                XCTAssertEqual(error as? QRCode.Failure, .empty)
            }
        }
    }

    func testRejectsOversizedUTF8Input() {
        for input in [
            String(repeating: "a", count: QRCode.maximumBytes + 1),
            String(repeating: "中", count: 667)
        ] {
            XCTAssertThrowsError(try QRCode.validate(input)) { error in
                XCTAssertEqual(error as? QRCode.Failure, .tooLong)
            }
        }
    }
}

final class QRCodeVisionIntegrationTests: XCTestCase {
    func testRejectsUnreadableImage() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try Data("not an image".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try QRCode.decodeImage(at: url)) { error in
            XCTAssertEqual(error as? QRCode.DecodeFailure, .unreadableImage)
        }
        XCTAssertThrowsError(try QRCode.decodeImage(data: Data("not an image".utf8))) { error in
            XCTAssertEqual(error as? QRCode.DecodeFailure, .unreadableImage)
        }
    }

    func testClipboardImageExtraction() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        XCTAssertNil(QRCode.clipboardImage(from: board))

        board.clearContents()
        board.setString("https://example.com", forType: .string)
        XCTAssertNil(QRCode.clipboardImage(from: board))

        let pngData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let tiffData = Data([0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00])
        let jpegData = Data([0xFF, 0xD8, 0xFF, 0xE0])

        board.clearContents()
        let item = NSPasteboardItem()
        item.setData(tiffData, forType: .tiff)
        item.setData(pngData, forType: .png)
        XCTAssertTrue(board.writeObjects([item]))
        XCTAssertEqual(QRCode.clipboardImage(from: board), .data(pngData))

        board.clearContents()
        board.setData(jpegData, forType: NSPasteboard.PasteboardType("public.jpeg"))
        XCTAssertEqual(QRCode.clipboardImage(from: board), .data(jpegData))

        board.clearContents()
        board.setData(tiffData, forType: .tiff)
        XCTAssertEqual(QRCode.clipboardImage(from: board), .data(tiffData))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }

        let imageURL = dir.appendingPathComponent("qr.png")
        try pngData.write(to: imageURL)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([imageURL as NSURL]))
        board.setData(tiffData, forType: .tiff)
        XCTAssertEqual(QRCode.clipboardImage(from: board), .file(imageURL))

        let textURL = dir.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: textURL)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([textURL as NSURL]))
        board.setData(tiffData, forType: .tiff)
        XCTAssertNil(QRCode.clipboardImage(from: board))
    }

    func testRoundTripSamples() throws {
        guard ProcessInfo.processInfo.environment["QUICKQR_RUN_VISION_TESTS"] == "1" else {
            throw XCTSkip("Set QUICKQR_RUN_VISION_TESTS=1 to run Core Image and Vision integration checks")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let samples = [
            "https://example.com/path?name=hello&value=123#section",
            "你好，世界！这是轻码。",
            "二维码 👋🌈🚀 café",
            "第一行\n第二行\n  保留首尾空格  ",
            "  https://example.com/  ",
            "a",
            String(repeating: "a", count: QRCode.maximumBytes)
        ]
        for (index, text) in samples.enumerated() {
            let result = try QRCode.generate(text)
            XCTAssertEqual(result.cgImage.bitsPerPixel, 8)
            try result.png.write(to: url)
            let decoded = try QRCode.decodeImage(at: url)
            XCTAssertEqual(decoded.text, text, "Round-trip failed for sample \(index)")
            let decodedData = try QRCode.decodeImage(data: result.png)
            XCTAssertEqual(decodedData.text, text, "Data round-trip failed for sample \(index)")
            XCTAssertEqual(decoded.preview.width, decoded.preview.height)
            XCTAssertLessThanOrEqual(decoded.preview.width, 720)
            guard NSBitmapImageRep(data: result.png)?.pixelsWide == result.cgImage.width else {
                XCTFail("PNG encoding failed for sample \(index)")
                continue
            }
        }
    }

    func testLargeImageWithDenseCode() throws {
        guard ProcessInfo.processInfo.environment["QUICKQR_RUN_VISION_TESTS"] == "1" else {
            throw XCTSkip("Set QUICKQR_RUN_VISION_TESTS=1 to run Core Image and Vision integration checks")
        }
        let text = String(repeating: "a", count: QRCode.maximumBytes)
        let canvas = try XCTUnwrap(CGContext(
            data: nil, width: 4096, height: 3072, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: 4096, height: 3072))
        canvas.interpolationQuality = .none
        canvas.draw(try QRCode.generate(text).cgImage, in: CGRect(x: 768, y: 256, width: 2560, height: 2560))
        let image = try XCTUnwrap(canvas.makeImage())
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]))
        let decoded = try QRCode.decodeImage(data: data)
        XCTAssertEqual(decoded.text, text)
        XCTAssertLessThanOrEqual(decoded.preview.width, 720)
    }

    func testRejectsImagesWithoutExactlyOneQRCode() throws {
        guard ProcessInfo.processInfo.environment["QUICKQR_RUN_VISION_TESTS"] == "1" else {
            throw XCTSkip("Set QUICKQR_RUN_VISION_TESTS=1 to run Core Image and Vision integration checks")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let canvas = try XCTUnwrap(CGContext(
            data: nil, width: 2560, height: 1280, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        canvas.scaleBy(x: 4, y: 4)
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: 640, height: 320))
        func writeImage() throws {
            let image = try XCTUnwrap(canvas.makeImage())
            let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: url)
        }
        try writeImage()
        XCTAssertThrowsError(try QRCode.decodeImage(at: url)) { error in
            XCTAssertEqual(error as? QRCode.DecodeFailure, .noCode)
        }
        canvas.interpolationQuality = .none
        canvas.draw(try QRCode.generate("first").cgImage, in: CGRect(x: 15, y: 15, width: 290, height: 290))
        canvas.draw(try QRCode.generate("second").cgImage, in: CGRect(x: 335, y: 15, width: 290, height: 290))
        try writeImage()
        XCTAssertThrowsError(try QRCode.decodeImage(at: url)) { error in
            XCTAssertEqual(error as? QRCode.DecodeFailure, .multipleCodes)
        }
    }
}
