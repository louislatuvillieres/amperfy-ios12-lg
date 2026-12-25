import Foundation
import UIKit
import os.log
import AmperfyKit

extension MarqueeLabel {
    func applyAmperfyStyle() {
        if trailingBuffer != 30.0 {
            self.trailingBuffer = 30.0
        }
        if leadingBuffer != 0.0 {
            self.leadingBuffer = 0.0
        }
        if animationDelay != 2.0 {
            self.animationDelay = 2.0
        }
        if type != .continuous {
            self.type = .continuous
        }
        if speed.value != 30.0 {
            self.speed = .rate(30.0)
        }
        if fadeLength != 10.0 {
            self.fadeLength = 10.0
        }
    }
}

extension UIView {
}

extension UITableView {
    func register(nibName: String) {
        self.register(UINib(nibName: nibName, bundle: nil), forCellReuseIdentifier: nibName)
    }
    
    func dequeueCell<CellType: UITableViewCell>(for tableView: UITableView, at indexPath: IndexPath) -> CellType {
        guard let cell = self.dequeueReusableCell(withIdentifier: CellType.typeName, for: indexPath) as? CellType else {
            os_log(.error, "The dequeued cell is not an instance of %s", CellType.typeName)
            return CellType()
        }
        return cell
    }
}

extension UITableViewController {
    func dequeueCell<CellType: UITableViewCell>(for tableView: UITableView, at indexPath: IndexPath) -> CellType {
        return self.tableView.dequeueCell(for: tableView, at: indexPath)
    }
}

extension UIViewController {
    var typeName: String {
        return Self.typeName
    }
}

extension UIImage {
    /// Scaled (up or down) to fit a side x side box, as a template image for tinting
    func fitted(in side: CGFloat) -> UIImage {
        let scale = min(side / size.width, side / size.height)
        let fittedSize = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: fittedSize).image { _ in
            draw(in: CGRect(origin: .zero, size: fittedSize))
        }.withRenderingMode(.alwaysTemplate)
    }
}
