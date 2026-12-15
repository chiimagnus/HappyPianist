import Foundation
import ImageIO
import MusicCore
import UniformTypeIdentifiers

/// The decoded picture and its measured bounds share one orientation and size.
/// Only already-authorized bytes are accepted; locators never cause I/O.
struct GrandStaffImageInk: Equatable {
    enum Failure: Error, Equatable {
        case unavailable(ScoreWrittenImage.Resource.UnavailableReason)
        case unsupportedDeclaration(Set<ScoreWrittenImage.Field>)
        case unrecognizedEncoding
        case mediaTypeMismatch(declared: String, actual: String)
        case decodingFailed
        case exceedsPixelBudget
        case nonPositiveExtent
        case unrepresentableExtent
    }

    let source: ScoreWrittenImage
    let bitmap: CGImage
    let bounds: GrandStaffGlyphBounds
    let actualType: String

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.source == rhs.source && lhs.bounds == rhs.bounds && lhs.actualType == rhs.actualType
            && lhs.bitmap.width == rhs.bitmap.width && lhs.bitmap.height == rhs.bitmap.height
    }

    static func resolve(_ value: ScoreWrittenImage,
                        metrics: GrandStaffEngravingMetrics,
                        editorial: ScoreEditorial? = nil) -> Result<Self, Failure> {
        guard value.unsupportedFields.isEmpty else {
            return .failure(.unsupportedDeclaration(value.unsupportedFields))
        }
        let data: Data
        switch value.resource {
        case let .available(bytes, _): data = bytes
        case let .unavailable(reason): return .failure(.unavailable(reason))
        }
        guard let source = CGImageSourceCreateWithData(data as CFData,
                [kCGImageSourceShouldCache: false] as CFDictionary),
              let typeName = CGImageSourceGetType(source) as String? else {
            return .failure(.unrecognizedEncoding)
        }
        if let declared = value.mediaType,
           let expected = UTType(mimeType: declared.lowercased()),
           let actual = UTType(typeName), !actual.conforms(to: expected) {
            return .failure(.mediaTypeMismatch(declared: declared, actual: typeName))
        }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let pixelWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let pixelHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              pixelWidth > 0, pixelHeight > 0 else { return .failure(.decodingFailed) }
        // ponytail: 原谱内嵌图示每张最多解码 16 Mi 像素，避免小压缩资源申请无界位图；
        // 更大图示需要先为原生图像消费者定义有界分块或下采样契约，不能静默裁切源图。
        let maximumDecodedPixels = 16 * 1024 * 1024
        guard pixelWidth <= maximumDecodedPixels / pixelHeight else {
            return .failure(.exceedsPixelBudget)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(pixelWidth, pixelHeight),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            return .failure(.decodingFailed)
        }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        func dpi(_ key: CFString) -> Double {
            guard let number = properties[key] as? NSNumber,
                  number.doubleValue.isFinite, number.doubleValue > 0 else { return 72 }
            return number.doubleValue
        }
        let rotated = (5...8).contains(orientation)
        let dpiX = dpi(rotated ? kCGImagePropertyDPIHeight : kCGImagePropertyDPIWidth)
        let dpiY = dpi(rotated ? kCGImagePropertyDPIWidth : kCGImagePropertyDPIHeight)
        // With no written scaling, use a 7 mm staff (40 tenths). Missing image
        // resolution means 72 dpi; neither default changes an explicit extent.
        let staffSpacePoints = metrics.physicalStaffSpacePoints ?? (7 * 72 / 25.4 / 4)
        let naturalWidth = Double(bitmap.width) * 72 / dpiX / staffSpacePoints
        let naturalHeight = Double(bitmap.height) * 72 / dpiY / staffSpacePoints
        let width: Double
        let height: Double
        switch (value.widthTenths, value.heightTenths) {
        case let (.some(x), .some(y)): width = x / 10; height = y / 10
        case let (.some(x), nil):
            width = x / 10; height = width * naturalHeight / naturalWidth
        case let (nil, .some(y)):
            height = y / 10; width = height * naturalWidth / naturalHeight
        case (nil, nil):
            // Explicit image extents remain absolute; editorial size sets only intrinsic sizing.
            let scale = metrics.editorialScale(editorial)
            width = naturalWidth * scale; height = naturalHeight * scale
        }
        guard width > 0, height > 0 else { return .failure(.nonPositiveExtent) }
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([width, height]) else {
            return .failure(.unrepresentableExtent)
        }
        let left: Double = switch value.horizontalAlignment {
        case .left, nil: 0
        case .center: -width / 2
        case .right: -width
        }
        let bottom: Double = switch value.verticalAlignment {
        case .bottom, nil: 0
        case .middle: -height / 2
        case .top: -height
        }
        return .success(.init(source: value, bitmap: bitmap,
            bounds: .init(minX: left, minY: bottom, maxX: left + width, maxY: bottom + height),
            actualType: typeName))
    }
}
