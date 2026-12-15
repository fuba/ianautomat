import Foundation
import ImageIO
import UIKit
import Vision

struct GoalScreenshot: Codable, Equatable {
    let jpeg: Data
    let text: String
    let width: Int
    let height: Int

    static func read(_ url: URL) async throws -> Self {
        guard url.isFileURL else { throw AppError.invalidImage }
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard (1...20_000_000).contains(size) else { throw AppError.invalidImage }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try await read(data)
    }

    static func read(_ data: Data) async throws -> Self {
        guard (1...20_000_000).contains(data.count) else { throw AppError.invalidImage }
        return try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1600
                  ] as CFDictionary),
                  let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.75),
                  jpeg.count <= 1_500_000 else { throw AppError.invalidImage }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            try VNImageRequestHandler(cgImage: image).perform([request])
            let lines = request.results?.prefix(500).compactMap { $0.topCandidates(1).first?.string } ?? []
            return Self(jpeg: jpeg, text: String(lines.joined(separator: "\n").prefix(16_000)),
                        width: image.width, height: image.height)
        }.value
    }

    var needsImage: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count < 30
    }
}
