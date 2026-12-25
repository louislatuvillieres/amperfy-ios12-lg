import Foundation
import UIKit
import CoreData
import os.log

class SsPlaylistSongsParserDelegate: SsSongParserDelegate {
    
    private let playlist: Playlist
    var items: [PlaylistItem]
    public private(set) var playlistHasBeenDetected = false
    
    init(playlist: Playlist, library: LibraryStorage, syncWave: SyncWave, subsonicUrlCreator: SubsonicUrlCreator) {
        self.playlist = playlist
        self.items = playlist.items
        super.init(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicUrlCreator)
    }
    
    override func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String]) {
        super.parser(parser, didStartElement: elementName, namespaceURI: namespaceURI, qualifiedName: qName, attributes: attributeDict)

        if elementName == "playlist" {
            guard let playlistId = attributeDict["id"] else { return }
            playlistHasBeenDetected = true
            if playlist.id != playlistId {
                playlist.id = playlistId
            }
            if let attributePlaylistName = attributeDict["name"] {
                playlist.name = attributePlaylistName
            }
        }
        
        if elementName == "entry" {
            let order = Int(parsedCount)
            var item: PlaylistItem?
            
            if order < items.count {
                item = items[order]
            } else {
                item = library.createPlaylistItem()
                item?.order = order
                playlist.add(item: item!)
            }
            if item?.playable?.id != songBuffer?.id {
                playlist.updateChangeDate()
            }
            item?.playable = songBuffer
        }
    }
    
    override func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch(elementName) {
        case "playlist":
            playlist.invalidateCachedItems()
            playlist.songCount = parsedCount
            if items.count > parsedCount {
                for i in Array(parsedCount...items.count-1) {
                    library.deletePlaylistItem(item: items[i])
                }
            }
        default:
            break
        }
        
        super.parser(parser, didEndElement: elementName, namespaceURI: namespaceURI, qualifiedName: qName)
    }
    
}

/// Only reads which songs the server has in a playlist, nothing is stored
class SsPlaylistSongIdsParserDelegate: SsXmlParser {
    
    private(set) var songIds = [String]()
    
    override func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String]) {
        super.parser(parser, didStartElement: elementName, namespaceURI: namespaceURI, qualifiedName: qName, attributes: attributeDict)
        if elementName == "entry", let id = attributeDict["id"] {
            songIds.append(id)
        }
    }
    
}
