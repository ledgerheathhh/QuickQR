import AppKit
import XCTest

final class QRCodeValidationTests: XCTestCase {
    func testAcceptsBoundaryLength() throws {
        let input = String(repeating: "a", count: QRCode.maximumBytes)
        XCTAssertEqual(try QRCode.validate(input).count, QRCode.maximumBytes)
    }

    func testRejectsEmptyInput() {
        for input in ["", " \n\t"] {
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
            try result.png.write(to: url)
            let decoded = try QRCode.decodeImage(at: url)
            XCTAssertEqual(decoded.text, text, "Round-trip failed for sample \(index)")
            XCTAssertEqual(decoded.preview.width, decoded.preview.height)
            XCTAssertLessThanOrEqual(decoded.preview.width, 720)
            guard NSBitmapImageRep(data: result.png)?.pixelsWide == result.cgImage.width else {
                XCTFail("PNG encoding failed for sample \(index)")
                continue
            }
        }
    }

    func testRejectsImagesWithoutExactlyOneQRCode() throws {
        guard ProcessInfo.processInfo.environment["QUICKQR_RUN_VISION_TESTS"] == "1" else {
            throw XCTSkip("Set QUICKQR_RUN_VISION_TESTS=1 to run Core Image and Vision integration checks")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        let canvas = try XCTUnwrap(CGContext(
            data: nil, width: 640, height: 320, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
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
