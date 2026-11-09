import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision

enum QRCode {
    static let maximumBytes = 2_000
    private static let context = CIContext(options: [.useSoftwareRenderer: true])

    enum Failure: LocalizedError, Equatable {
        case empty, tooLong, generation

        var errorDescription: String? {
            switch self {
            case .empty: return "Enter text or a link to make a QR code."
            case .tooLong: return "Shorten the text to 2,000 UTF-8 bytes or less."
            case .generation: return "Couldn’t make a QR code. Shorten the text and try again."
            }
        }
    }

    enum DecodeFailure: LocalizedError {
        case unreadableImage, recognition, noCode, multipleCodes, noText

        var errorDescription: String? {
            switch self {
            case .unreadableImage: return "Couldn’t open this image. Choose another one."
            case .recognition: return "Couldn’t scan this image. Try another one."
            case .noCode: return "No QR code found. Try a clearer image."
            case .multipleCodes: return "Multiple QR codes found. Crop the image to one code."
            case .noText: return "This QR code has no readable text."
            }
        }
    }

    struct Result: @unchecked Sendable {
        let cgImage: CGImage
        let png: Data
        var image: NSImage {
            NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
    }

    struct Decoded: @unchecked Sendable {
        let text: String
        let preview: CGImage
    }

    static func generate(_ text: String) throws -> Result {
        let data = try validate(text)
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { throw Failure.generation }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage else { throw Failure.generation }

        // Four white modules on every side are required for reliable scanning.
        let bounds = code.extent.insetBy(dx: -4, dy: -4)
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: bounds)
        let scale = max(4, floor(1024 / bounds.width))
        let output = code.composited(over: white)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(output, from: output.extent) else {
            throw Failure.generation
        }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            png,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { throw Failure.generation }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.generation }
        return Result(cgImage: cgImage, png: png as Data)
    }

    static func validate(_ text: String) throws -> Data {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.empty
        }
        let data = Data(text.utf8)
        guard data.count <= maximumBytes else { throw Failure.tooLong }
        return data
    }

    static func decodeImage(at url: URL) throws -> Decoded {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw DecodeFailure.unreadableImage
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32)
            .flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        do {
            try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        } catch {
            throw DecodeFailure.recognition
        }
        let codes = request.results ?? []
        guard let code = codes.first else { throw DecodeFailure.noCode }
        guard codes.count == 1 else { throw DecodeFailure.multipleCodes }
        guard let text = code.payloadStringValue, !text.isEmpty else { throw DecodeFailure.noText }
        guard let preview = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 720
        ] as CFDictionary) else { throw DecodeFailure.unreadableImage }
        return Decoded(text: text, preview: preview)
    }
}
