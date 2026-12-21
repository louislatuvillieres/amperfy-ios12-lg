import Foundation
import CoreData
import UIKit
// Implementation-only: keeps libwebp out of AmperfyKit's public interface (app and tests don't link it)
@_implementationOnly import libwebp

public enum ImageStatus: Int16 {
    case IsDefaultImage = 0
    case NotChecked = 1
    case CustomImage = 2
    case FetchError = 3
}

public struct ArtworkRemoteInfo {
    public var id: String
    public var type: String
}

public class Artwork: NSObject {
    
    public let managedObject: ArtworkMO
    
    public init(managedObject: ArtworkMO) {
        self.managedObject = managedObject
    }

    public var id: String {
        get { return managedObject.id }
        set { if managedObject.id != newValue { managedObject.id = newValue } }
    }
    
    public var type: String {
        get { return managedObject.type }
        set { if managedObject.type != newValue { managedObject.type = newValue } }
    }
    
    public var status: ImageStatus {
        get { return ImageStatus(rawValue: managedObject.status) ?? .NotChecked }
        set { managedObject.status = newValue.rawValue }
    }
    
    public var url: String {
        get { return managedObject.url ?? "" }
        set {
            if managedObject.url != newValue {
                status = .NotChecked
                managedObject.url = newValue
            }
        }
    }

    public var image: UIImage? {
        var img: UIImage?
        switch status {
        case .CustomImage:
            if let data = managedObject.imageData {
                // WebP fallback for artworks stored before downloads were converted
                img = UIImage(data: data as Data) ?? WebPImageDecoder.image(fromWebP: data as Data)
            }
        default:
            break
        }
        return img
    }
    
    public func setImage(fromData: Data?) {
        managedObject.imageData = fromData
    }
    
    public var owners: [AbstractLibraryEntity] {
        var returnOwners = [AbstractLibraryEntity]()
        guard let ownersSet = managedObject.owners, let ownersMO = ownersSet.allObjects as? [AbstractLibraryEntityMO] else { return returnOwners }
        
        for ownerMO in ownersMO {
            returnOwners.append(AbstractLibraryEntity(managedObject: ownerMO))
        }
        return returnOwners
    }
    
    public var remoteInfo: ArtworkRemoteInfo {
        get { return ArtworkRemoteInfo(id: managedObject.id, type: managedObject.type) }
        set {
            self.id = newValue.id
            self.type = newValue.type
        }
    }
    
    override public func isEqual(_ object: Any?) -> Bool {
        guard let object = object as? Artwork else { return false }
        return managedObject == object.managedObject
    }
    
}

extension Artwork: Downloadable {
    public var objectID: NSManagedObjectID { return managedObject.objectID }
    public var isCached: Bool { return false }
    public var displayString: String { return "Artwork id: \(id), type: \(type)" }
}

/// iOS 12 cannot decode WebP (native support starts with iOS 14) and some servers (e.g. Aurral) only serve WebP cover art
enum WebPImageDecoder {
    
    static func isWebP(_ data: Data) -> Bool {
        return data.count >= 12 &&
            data.prefix(4).elementsEqual("RIFF".utf8) &&
            data.dropFirst(8).prefix(4).elementsEqual("WEBP".utf8)
    }
    
    static func image(fromWebP data: Data) -> UIImage? {
        guard isWebP(data) else { return nil }
        var width: Int32 = 0
        var height: Int32 = 0
        let decoded: UnsafeMutablePointer<UInt8>? = data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return WebPDecodeRGBA(base, buffer.count, &width, &height)
        }
        guard let rgba = decoded, width > 0, height > 0 else { return nil }
        defer { WebPFree(rgba) }
        let bytesPerRow = Int(width) * 4
        let pixels = Data(bytes: rgba, count: bytesPerRow * Int(height))
        guard let provider = CGDataProvider(data: pixels as CFData),
              let cgImage = CGImage(width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cgImage)
    }
    
    /// WebP data becomes JPEG data iOS 12 can display; any other data is returned unchanged
    static func displayableImageData(from data: Data) -> Data? {
        guard isWebP(data) else { return data }
        return image(fromWebP: data)?.jpegData(compressionQuality: 0.9)
    }
}
