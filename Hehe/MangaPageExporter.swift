import Foundation
import UniformTypeIdentifiers
import Photos
import SwiftUI

enum MangaPageExporter {
    enum ExportError: LocalizedError {
        case noPhotoAccess
        var errorDescription: String? {
            "Нет разрешения на добавление в Фото. Оригинал можно сохранить в Файлы."
        }
    }

    static func saveToPhotos(_ image: MangaOriginalImage, filename: String) async throws {
        try Task.checkCancellation()
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        try Task.checkCancellation()
        guard status == .authorized || status == .limited else { throw ExportError.noPhotoAccess }
        // Import the original compressed resource, not a rendered UIImage.
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = filename + "." + image.fileExtension
            options.uniformTypeIdentifier = image.type.identifier
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: image.data, options: options)
        }
    }
}

/// A fallback for denied Photos access or an original codec that Photos
/// cannot import. The document writes exactly the source bytes.
struct MangaPageFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.image, .data] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
