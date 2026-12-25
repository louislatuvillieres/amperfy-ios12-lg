import Foundation
import CoreData

@objc(DirectoryMO)
public final class DirectoryMO: AbstractLibraryEntityMO {

    static func getSearchPredicate(searchText: String) -> NSPredicate {
        var predicate: NSPredicate = NSPredicate.alwaysTrue
        if searchText.count > 0 {
            predicate = NSPredicate(format: "%K contains[cd] %@", #keyPath(DirectoryMO.name), searchText)
        }
        return predicate
    }

}

extension DirectoryMO: CoreDataIdentifyable {
    
    static var identifierKey: KeyPath<DirectoryMO, String?> {
        return \DirectoryMO.name
    }
    
}
