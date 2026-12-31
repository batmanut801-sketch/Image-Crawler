//
//  ImageDecoding.swift
//  Image Crawler
//
//  ImageIO helpers: figure out whether downloaded bytes really are an image,
//  read its pixel size and build a small thumbnail for the gallery grid.
//

import Foundation
import CryptoKit
import ImageIO
import UIKit

struct ImageInfo {
    let width: Int
    let height: Int
    let typeIdentifier: String?
}

enum ImageFormat: String {
    case jpeg
    case png
    case gif
    case webp
    case other
}

enum ImageDecoding {
    /// SHA-256 of the image bytes, used to recognise the same picture saved twice.
    static func contentHash(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The real type of the downloaded bytes, read from the file signature.
    static func format(of data: Data) -> ImageFormat {
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return .png }
        if data.starts(with: Array("GIF8".utf8)) { return .gif }
        if data.count >= 12,
           data.starts(with: Array("RIFF".utf8)),
           data.dropFirst(8).starts(with: Array("WEBP".utf8)) {
            return .webp
        }
        return .other
    }

    /// Builds an animated UIImage from a GIF with several frames, honouring each
    /// frame's delay. Returns nil for anything else (or when decoding fails), so
    /// callers can fall back to the still image.
    static func animatedImage(from data: Data) -> UIImage? {
        guard format(of: data) == .gif else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 1 else { return nil }
        var frames: [UIImage] = []
        var duration: TimeInterval = 0
        for index in 0..<frameCount {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: cgImage, scale: 1, orientation: .up))
            duration += frameDelay(from: source, index: index)
        }
        guard frames.count > 1, duration > 0 else { return nil }
        return UIImage.animatedImage(with: frames, duration: duration)
    }

    private static func frameDelay(from source: CGImageSource, index: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return 0.1
        }
        if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber, unclamped.doubleValue > 0 {
            return unclamped.doubleValue
        }
        if let clamped = gif[kCGImagePropertyGIFDelayTime] as? NSNumber, clamped.doubleValue > 0 {
            return clamped.doubleValue
        }
        return 0.1
    }

    static func inspect(data: Data) -> ImageInfo? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        guard CGImageSourceGetCount(source) > 0 else { return nil }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        guard width > 0, height > 0 else { return nil }
        return ImageInfo(width: width, height: height, typeIdentifier: CGImageSourceGetType(source) as String?)
    }

    static func thumbnailData(from data: Data, maxPixel: Int = 360) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: false
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cgImage)
        return image.jpegData(compressionQuality: 0.7)
    }
}
