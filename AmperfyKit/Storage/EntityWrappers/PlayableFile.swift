import Foundation
import CoreData

public class PlayableFile: NSObject {
    
    public let managedObject: PlayableFileMO

    public init(managedObject: PlayableFileMO) {
        self.managedObject = managedObject
    }

    public var info: AbstractPlayable? {
        get {
            guard let songMO = managedObject.info else { return nil }
            return AbstractPlayable(managedObject: songMO)
        }
        set {
            guard let playable = newValue else {
                managedObject.info = nil
                return
            }
            managedObject.info = playable.playableManagedObject
        }
    }
    
    public var data: Data? {
        get {
            return managedObject.data
        }
        set {
            managedObject.data = newValue
        }
    }
    
    override public func isEqual(_ object: Any?) -> Bool {
        guard let object = object as? PlayableFile else { return false }
        return managedObject == object.managedObject
    }

}

/// The downloaded audio files, next to the database. A PlayableFile entry marks a song as downloaded; its data is only
/// set by older versions, which kept the audio in the database (see LibraryUpdater).
enum PlayableFileStore {
    
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PlayableFiles", isDirectory: true)
    private static let defaultFileExtension = "mp3"
    // AVPlayer needs the right extension, so it is part of the file name
    private static let fileExtensions = ["mp3", "m4a", "flac", "aac", "wav", "aiff"]
    
    private static func candidates(forId id: String) -> [URL] {
        let fileName = StringHasher.md5Hex(dataString: id)
        return fileExtensions.map { directory.appendingPathComponent(fileName).appendingPathExtension($0) }
    }
    
    static func url(forId id: String) -> URL? {
        return candidates(forId: id).first { FileManager.default.fileExists(atPath: $0.path) }
    }
    
    /// Not moveItem: the sandbox can forbid to remove a file of a background transfer, iOS cleans those up itself.
    /// On APFS the copy is a clone, whatever its size.
    static func store(fileAt sourceURL: URL, forId id: String) throws -> URL {
        let targetURL = try prepareTarget(forId: id, format: sourceURL.audioFileFormat)
        try FileManager.default.copyItem(at: sourceURL, to: targetURL)
        try? FileManager.default.removeItem(at: sourceURL)
        return targetURL
    }
    
    static func store(data: Data, forId id: String) throws -> URL {
        let targetURL = try prepareTarget(forId: id, format: data.audioFileFormat)
        try data.write(to: targetURL, options: .atomic)
        return targetURL
    }
    
    private static func prepareTarget(forId id: String, format: AudioFileFormat?) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        delete(forId: id)
        return directory.appendingPathComponent(StringHasher.md5Hex(dataString: id))
            .appendingPathExtension(format?.fileExtension ?? defaultFileExtension)
    }
    
    static func delete(forId id: String) {
        candidates(forId: id).forEach { try? FileManager.default.removeItem(at: $0) }
    }
    
    static func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }
    
    static var sizeInByte: Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64($1.fileSizeInByte ?? 0) }
    }
    
}

extension URL {
    var fileSizeInByte: Int? {
        return (try? resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }
    
    var audioFileFormat: AudioFileFormat? {
        guard let file = try? FileHandle(forReadingFrom: self) else { return nil }
        defer { file.closeFile() }
        return file.readData(ofLength: 12).audioFileFormat
    }
}
