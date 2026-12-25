import Foundation
import UIKit
import os.log

public typealias VoidFunctionCallback = () -> Void

public protocol CustomEquatable {
    func isEqualTo(_ other: CustomEquatable) -> Bool
}

extension CustomEquatable where Self: Equatable {
    public func isEqualTo(_ other: CustomEquatable) -> Bool {
        if let other = other as? Self { return self == other }
        return false
    }
}

extension Bool {
    public mutating func toggle() {
        self = !self
    }
    
    public static func random(probabilityForTrueInPercent probability: Float) -> Bool{
        return Float.random(in: 0..<100) <= probability
    }
}

extension Int16 {
    public static func isValid(value: Int) -> Bool {
        return !((value < Int16.min) || (value > Int16.max))
    }
}

extension Int32 {
    public static func isValid(value: Int) -> Bool {
        return !((value < Int32.min) || (value > Int32.max))
    }
}

extension Int64 {
    public var asByteString: String {
        return ByteCountFormatter.string(fromByteCount: self, countStyle: ByteCountFormatter.CountStyle.decimal)
    }
}

extension Int {
    public var asDurationString: String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: TimeInterval(self))!
    }
    
}

extension String {
    public func isFoundBy(searchText: String) -> Bool {
        return self.lowercased().contains(searchText.lowercased())
    }
    
    public static var uppercaseAsciiLetters: String {
        return "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    }
    
    public static func generateRandomString(ofLength length: Int) -> String {
        let letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        return String((0..<length).map{ _ in letters.randomElement()! })
    }
    
    private var html2AttributedString: NSAttributedString? {
        Data(utf8).html2AttributedString
    }
    public var html2String: String {
        html2AttributedString?.string.html2AttributedString?.string ?? ""
    }
}

extension Array {
    public func chunked(intoSubarrayCount chunkCount: Int) -> [[Element]] {
        let chuckSize: Int = Int(ceil(Float(count)/Float(chunkCount)))
        return chunked(intoSubarraySize: chuckSize)
    }
    
    public func chunked(intoSubarraySize size: Int) -> [[Element]] {
        guard count > 0 else { return [[Element]]() }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
    
    /// Picks `n` random elements (partial Fisher-Yates shuffle approach)
    public subscript (randomPick n: Int) -> [Element] {
        var copy = self
        for i in stride(from: count - 1, to: count - n - 1, by: -1) {
            copy.swapAt(i, Int(arc4random_uniform(UInt32(i + 1))))
        }
        return Array(copy.suffix(n))
    }
}

extension UIColor {
    // 007AFF
    // r:0 g:122 b:255
    // App accent, fixed rather than read from UIView().tintColor so a custom window tint can't change it
    /// Apple Music pink
    public static let appAccent = UIColor(red: 250/255, green: 45/255, blue: 72/255, alpha: 1)
    
    public static var gold: UIColor {
        return UIColor(displayP3Red: 241/255, green: 194/255, blue: 66/255, alpha: 1.0)
    }
    
    public static var labelColor: UIColor {
        if #available(iOS 13.0, *) {
            return UIColor.label
        } else {
            return UIColor.black
        }
    }
    
    public static var fillColor: UIColor {
        if #available(iOS 13.0, *) {
            return UIColor.systemFill
        } else {
            return UIColor(displayP3Red: 217/255, green: 214/255, blue: 209/255, alpha: 1.0)
        }
    }

    public static var secondaryLabelColor: UIColor {
        if #available(iOS 13.0, *) {
            return UIColor.secondaryLabel
        } else {
            return UIColor.systemGray
        }
    }
    
    public static var backgroundColor: UIColor {
        if #available(iOS 13.0, *) {
            return UIColor.systemBackground
        } else {
            return UIColor.white
        }
    }
}

extension UIActivityIndicatorView {
}

extension NSObject {
    public class var typeName: String {
        return String(describing: self)
    }
}

extension Data {
    public var html2AttributedString: NSAttributedString? {
        return try? NSAttributedString(data: self, options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil)
    }
    public var html2String: String { html2AttributedString?.string.html2String ?? "" }
}

extension Date {
    public var asIso8601String: String {
        let dateFormatter = ISO8601DateFormatter()
        return dateFormatter.string(from: self)
    }
    
    public var asShortDayMonthString: String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "d. MMMM"
        dateFormatter.timeZone = NSTimeZone(name: "UTC")! as TimeZone
        return dateFormatter.string(from: self)
    }
}

extension URLComponents {
    public mutating func addQueryItem(name: String, value: Int) {
        self.addQueryItem(name: name, value: String(value))
    }
    
    public mutating func addQueryItem(name: String, value: String) {
        let queryItem = URLQueryItem(name: name, value: value)
        var queryItems = self.queryItems ?? [URLQueryItem]()
        queryItems.append(queryItem)
        self.queryItems = queryItems
    }
}

extension Array {
    public func element(at index: Int) -> Element? {
        return index < self.count ? self[index] : nil
    }
}

extension Array where Element == String {
    public func sortAlphabeticallyAscending() -> [String] {
        return self.sorted{ $0.localizedStandardCompare($1) == ComparisonResult.orderedAscending }
    }
    public func sortAlphabeticallyDescending() -> [String] {
        return self.sorted{ $0.localizedStandardCompare($1) == ComparisonResult.orderedDescending }
    }
}

extension UIView {
    public var screenshot: UIImage? {
        UIGraphicsBeginImageContextWithOptions(layer.frame.size, false, 0)
        defer {
            UIGraphicsEndImageContext()
        }
        guard let context = UIGraphicsGetCurrentContext() else { return nil }
        layer.render(in: context)
        return UIGraphicsGetImageFromCurrentImageContext()
    }

}


extension UIAlertController {
    /*
     Workaround to avoid false 'LayoutConstraints' warning:
     
     "2019-04-12 15:33:29.584076+0200 Appname[4688:39368] [LayoutConstraints] Unable to simultaneously satisfy constraints.
         Probably at least one of the constraints in the following list is one you don't want.
         Try this:
             (1) look at each constraint and try to figure out which you don't expect;
             (2) find the code that added the unwanted constraint or constraints and fix it.
     (
         "<NSLayoutConstraint:0x6000025a1e50 UIView:0x7f88fcf6ce60.width == - 16   (active)>"
     )

     Will attempt to recover by breaking constraint
     <NSLayoutConstraint:0x6000025a1e50 UIView:0x7f88fcf6ce60.width == - 16   (active)>"
     
     Found fix for this here:
     https://stackoverflow.com/questions/55653187/swift-default-alertviewcontroller-breaking-constraints
     --> Remove invalid constrain from UIAlertController
     */
    public func pruneNegativeWidthConstraintsToAvoidFalseConstraintWarnings() {
        for subview in self.view.subviews {
            for constraint in subview.constraints where constraint.debugDescription.contains("width == - 16") {
                subview.removeConstraint(constraint)
            }
        }
    }
    
    public func setOptionsForIPadToDisplayPopupCentricIn(view: UIView) {
        if let popoverController = self.popoverPresentationController {
            popoverController.sourceView = view
            popoverController.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
            popoverController.permittedArrowDirections = []
        }
    }
}

extension UIAlertAction {
    public convenience init(title: String?, image: UIImage, style: Style, handler: ((UIAlertAction) -> Void)? = nil) {
        self.init(title: title, style: style, handler: handler)
        self.actionImage = image
    }

    public var actionImage: UIImage {
        get { return self.value(forKey: "image") as? UIImage ?? UIImage() }
        set(image) { self.setValue(image, forKey: "image") }
    }
}

extension UISlider {
    public func setUnicolorThumbImage(thumbSize: CGFloat, color: UIColor, for state: UIControl.State){
        let thumbImage = createThumbImage(size: thumbSize, color: color)
        self.setThumbImage(thumbImage, for: state)
    }

    private func createThumbImage(size: CGFloat, color: UIColor) -> UIImage {
        let layerFrame = CGRect(x: 0, y: 0, width: size, height: size)

        let shapeLayer = CAShapeLayer()
        shapeLayer.path = CGPath(ellipseIn: layerFrame.insetBy(dx: 1, dy: 1), transform: nil)
        shapeLayer.fillColor = color.cgColor
        shapeLayer.strokeColor = color.withAlphaComponent(0.65).cgColor

        let layer = CALayer.init()
        layer.frame = layerFrame
        layer.addSublayer(shapeLayer)
        return self.imageFromLayer(layer: layer)
    }

    private func imageFromLayer(layer: CALayer) -> UIImage {
        UIGraphicsBeginImageContextWithOptions(layer.frame.size, false, UIScreen.main.scale)
        layer.render(in: UIGraphicsGetCurrentContext()!)
        let outputImage = UIGraphicsGetImageFromCurrentImageContext()!
        UIGraphicsEndImageContext()
        return outputImage
    }
}

extension UIImage {
    public func invertedImage() -> UIImage? {
        guard let cgImage = self.cgImage else { return nil }
        let ciImage = CoreImage.CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIColorInvert") else { return nil }
        filter.setDefaults()
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        let context = CIContext(options: nil)
        guard let outputImage = filter.outputImage else { return nil }
        guard let outputImageCopy = context.createCGImage(outputImage, from: outputImage.extent) else { return nil }
        return UIImage(cgImage: outputImageCopy, scale: self.scale, orientation: .up)
    }
}

extension NSPredicate {
    public static var alwaysTrue = NSPredicate(format: "nil == nil")
}

extension UIDevice {
    public var totalDiskCapacityInByte: Int64? {
        let fileURL = URL(fileURLWithPath:"/")
        guard let values = try? fileURL.resourceValues(forKeys: [.volumeTotalCapacityKey]),
              let capacity = values.volumeTotalCapacity else { return nil }
        return Int64(capacity)
    }
    
    public var availableDiskCapacityInByte: Int64? {
        return Self.availableDiskCapacityInByte
    }
    
    /// Free space on the data volume holding the app (not "/", the read-only system volume). Safe off the main thread.
    public static var availableDiskCapacityInByte: Int64? {
        let fileURL = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? fileURL.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
              let capacity = values.volumeAvailableCapacity else { return nil }
        return Int64(capacity)
    }
}

