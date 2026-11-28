import CoreGraphics
import CoreImage
import Foundation

/// Enhances contrast and sharpness of translucent League of Legends chat crops
/// before feeding them into Apple's Vision OCR engine.
public final class ImagePreprocessor: @unchecked Sendable {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init() {}

    public func prepareForOCR(_ image: CGImage, enhanceContrast: Bool) -> CGImage {
        guard enhanceContrast else { return image }

        var ciImage = CIImage(cgImage: image)

        // Upscale small crops slightly so small diacritics (Vietnamese tone marks, Thai vowels) read accurately.
        if image.width < 700 {
            let scale = min(2.0, 900.0 / Double(max(image.width, 1)))
            if let lanczos = CIFilter(name: "CILanczosScaleTransform") {
                lanczos.setValue(ciImage, forKey: kCIInputImageKey)
                lanczos.setValue(scale, forKey: kCIInputScaleKey)
                lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
                if let output = lanczos.outputImage {
                    ciImage = output
                }
            }
        }

        // Mild contrast boost helps white/blue/yellow LoL chat pop against translucent gameplay backgrounds.
        if let colorControls = CIFilter(name: "CIColorControls") {
            colorControls.setValue(ciImage, forKey: kCIInputImageKey)
            colorControls.setValue(1.25, forKey: kCIInputContrastKey)
            colorControls.setValue(0.02, forKey: kCIInputBrightnessKey)
            colorControls.setValue(0.85, forKey: kCIInputSaturationKey)
            if let output = colorControls.outputImage {
                ciImage = output
            }
        }

        if let sharpen = CIFilter(name: "CIUnsharpMask") {
            sharpen.setValue(ciImage, forKey: kCIInputImageKey)
            sharpen.setValue(1.2, forKey: kCIInputRadiusKey)
            sharpen.setValue(0.45, forKey: kCIInputIntensityKey)
            if let output = sharpen.outputImage {
                ciImage = output
            }
        }

        return ciContext.createCGImage(ciImage, from: ciImage.extent) ?? image
    }
}
