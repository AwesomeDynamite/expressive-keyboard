//
//  WordPhotos.swift
//  Expressive-Keyboard
//
//  The person's own photos as word pictures: real photos of family, pets, and places often
//  mean more than a drawing. Photos are saved small to the shared container (like chosen
//  pictograms), so they show offline and in the keyboard. They never leave the device.
//

import SwiftUI
import UIKit

enum WordPhotos {
    /// Width and height photos are saved at: sharp on the largest tiles, small enough to keep
    /// the keyboard well within its memory limit.
    static let savedSize: CGFloat = 300

    /// Crops the photo to a centered square, shrinks it, saves it, and returns its picture ID.
    static func save(_ image: UIImage) throws -> Int {
        let side = min(image.size.width, image.size.height)
        let scale = savedSize / side
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (savedSize - drawSize.width) / 2, y: (savedSize - drawSize.height) / 2)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: savedSize, height: savedSize), format: format)
        let data = renderer.jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }

        // Negative IDs mark photos (see `Pictograms.isPhoto`).
        var id: Int
        repeat {
            id = -Int.random(in: 1...Int(Int32.max))
        } while SharedStorage.hasSavedPictogram(id)
        try SharedStorage.savePictogram(data, id: id)
        return id
    }
}

/// The system camera, for taking a photo to use as a word's picture.
struct CameraPicker: UIViewControllerRepresentable {
    var onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onPick(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
