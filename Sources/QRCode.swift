import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision

extension String {
    // Canonically equivalent strings can encode different QR payloads.
    func hasSameUTF8(as other: String) -> Bool {
        utf8.elementsEqual(other.utf8)
    }
}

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

    enum ClipboardImage: Equatable {
        case file(URL)
        case data(Data)
    }

    static func generate(_ text: String) throws -> Result {
        try validate(text)
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { throw Failure.generation }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage else { throw Failure.generation }

        // Four white modules on every side are required for reliable scanning.
        let bounds = code.extent.insetBy(dx: -4, dy: -4)
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: bounds)
        let scale = max(4, floor(1024 / bounds.width))
        let output = code.composited(over: white)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(
            output, from: output.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()
        ) else {
            throw Failure.generation
        }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            png,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { throw Failure.generation }
        // Integer scaling repeats rows, so the PNG Up filter encodes most rows as zeros.
        CGImageDestinationAddImage(destination, cgImage, [
            kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGCompressionFilter: IMAGEIO_PNG_FILTER_UP]
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.generation }
        return Result(cgImage: cgImage, png: png as Data)
    }

    static func validate(_ text: String) throws {
        guard text.unicodeScalars.contains(where: { !CharacterSet.whitespacesAndNewlines.contains($0) }) else {
            throw Failure.empty
        }
        guard text.utf8.count <= maximumBytes else { throw Failure.tooLong }
    }

    static func decodeImage(at url: URL) throws -> Decoded {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw DecodeFailure.unreadableImage
        }
        return try decodeImage(from: source)
    }

    static func decodeImage(data: Data) throws -> Decoded {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw DecodeFailure.unreadableImage
        }
        return try decodeImage(from: source)
    }

    static func clipboardImage(from board: NSPasteboard) -> ClipboardImage? {
        let fileURLs = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if let imageURL = fileURLs.first(where: isImageFileURL) {
            return .file(imageURL)
        }
        if !fileURLs.isEmpty {
            return nil
        }
        if let png = board.data(forType: .png), !png.isEmpty {
            return .data(png)
        }
        for type in board.types ?? [] where type != .tiff {
            if UTType(type.rawValue)?.conforms(to: .image) == true,
               let data = board.data(forType: type), !data.isEmpty {
                return .data(data)
            }
        }
        if let tiff = board.data(forType: .tiff), !tiff.isEmpty {
            return .data(tiff)
        }
        if let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation, !tiff.isEmpty {
            return .data(tiff)
        }
        return nil
    }

    private static func isImageFileURL(_ url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath()
        if let type = try? resolved.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return type.conforms(to: .image)
        }
        return UTType(filenameExtension: resolved.pathExtension)?.conforms(to: .image) == true
    }

    private static func decodeImage(from source: CGImageSource) throws -> Decoded {
        // Bound the image passed to Vision and apply EXIF orientation only once.
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2_048
        ] as CFDictionary) else { throw DecodeFailure.unreadableImage }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        do {
            try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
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
