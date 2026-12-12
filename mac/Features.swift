// Local feature extraction only. The Atlas app owns the installed image model.
import Foundation
import CoreML
import Vision
import ImageIO

struct Request: Decodable {
    let path: String
    let ocr: Bool?
}
struct Result: Encodable {
    let vector: String
    let fingerprint: String
    let boxes: [[Double]]
    let text: String
    let width: Int
    let height: Int
}
enum ProbeError: Error { case unreadable, unsupported }
let home = FileManager.default.homeDirectoryForCurrentUser
let url = home.appendingPathComponent("Library/Application Support/Atlas/Models/ViT-B-16-SigLIP2_image_8bit.mlmodelc")
let configuration = MLModelConfiguration()
configuration.computeUnits = .all
let model = try? MLModel(contentsOf: url, configuration: configuration)

func inspect(_ item: Request) throws -> Result {
    guard let model = model else { throw ProbeError.unsupported }
    let file = URL(fileURLWithPath: item.path)
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: item.ocr == true ? 1680 : 512
    ]
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
          let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          let constraint = model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint
    else { throw ProbeError.unreadable }
    var luminance = [UInt8](repeating: 0, count: 32 * 32)
    let drawn = luminance.withUnsafeMutableBytes { pixels -> Bool in
        guard let buffer = CGContext(data: pixels.baseAddress, width: 32, height: 32,
            bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        buffer.interpolationQuality = .high
        buffer.draw(cg, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        return true
    }
    guard drawn else { throw ProbeError.unreadable }
    let input = try MLFeatureValue(cgImage: cg, constraint: constraint, options: [
        .cropAndScale: VNImageCropAndScaleOption.scaleFill.rawValue
    ])
    let data = try MLDictionaryFeatureProvider(dictionary: ["image": input])
    let output = try model.prediction(from: data)
    guard let vector = output.featureValue(for: "embedding")?.multiArrayValue, vector.count == 768
    else { throw ProbeError.unsupported }
    let numbers = (0..<vector.count).map { vector[$0].floatValue }
    var text = ""
    var boxes: [[Double]] = []
    if item.ocr == true {
        let ocr = VNRecognizeTextRequest()
        ocr.recognitionLevel = .fast
        ocr.usesLanguageCorrection = false
        ocr.minimumTextHeight = 0.003
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        if (try? handler.perform([ocr])) != nil {
            boxes = (ocr.results ?? []).prefix(100).map {
                let b = $0.boundingBox
                return [b.minX, b.minY, b.width, b.height]
            }
            text = (ocr.results ?? []).prefix(100).compactMap {
                $0.topCandidates(1).first?.string
            }.joined(separator: " ")
        }
    }
    return Result(vector: numbers.withUnsafeBytes { Data($0).base64EncodedString() },
                  fingerprint: Data(luminance).base64EncodedString(),
                  boxes: boxes, text: String(text.prefix(2400)), width: cg.width, height: cg.height)
}
if model == nil { exit(3) }
while let line = readLine() {
    autoreleasepool {
        let data: Data
        do {
            let item = try JSONDecoder().decode(Request.self, from: Data(line.utf8))
            data = try JSONEncoder().encode(inspect(item))
        } catch { data = Data("{}".utf8) }
        FileHandle.standardOutput.write(data + Data([10]))
    }
}
