import XCTest
import UIKit
@testable import AmperfyKit

class UtilitiesTest: XCTestCase {

    func testInt16Valid() {
        XCTAssertTrue(Int16.isValid(value: Int(Int16.max)))
        XCTAssertTrue(Int16.isValid(value: Int(Int16.min)))
        XCTAssertTrue(Int16.isValid(value: Int(0)))
        XCTAssertTrue(Int16.isValid(value: Int(Int16.min)+1))
        XCTAssertTrue(Int16.isValid(value: Int(Int16.max)-1))
    }

    func testInt16Invalid() {
        XCTAssertFalse(Int16.isValid(value: Int(Int16.max)+1))
        XCTAssertFalse(Int16.isValid(value: Int(Int16.min)-1))
        XCTAssertFalse(Int16.isValid(value: Int(Int32.min)))
        XCTAssertFalse(Int16.isValid(value: Int(Int32.max)))
    }
    
    func testInt32Valid() {
        XCTAssertTrue(Int32.isValid(value: Int(Int32.max)))
        XCTAssertTrue(Int32.isValid(value: Int(Int32.min)))
        XCTAssertTrue(Int32.isValid(value: Int(0)))
        XCTAssertTrue(Int32.isValid(value: Int(Int32.min+1)))
        XCTAssertTrue(Int32.isValid(value: Int(Int32.max-1)))
    }

    func testInt32Invalid() {
        XCTAssertFalse(Int32.isValid(value: Int(Int32.max)+1))
        XCTAssertFalse(Int32.isValid(value: Int(Int32.min)-1))
        XCTAssertFalse(Int32.isValid(value: Int(Int64.min)))
        XCTAssertFalse(Int32.isValid(value: Int(Int64.max)))
    }


    // 4x2 lossless WebP: left half red, right half blue (what Aurral-like servers send as cover art)
    static let webPSample = Data(base64Encoded: "UklGRiIAAABXRUJQVlA4TBYAAAAvA0AAAA8Q87//8x8OFAIIgIImov/x")!

    func testWebPIsDecodedForIOS12() {
        XCTAssertTrue(WebPImageDecoder.isWebP(Self.webPSample))
        guard let image = WebPImageDecoder.image(fromWebP: Self.webPSample) else { XCTFail(); return }
        XCTAssertEqual(image.size, CGSize(width: 4, height: 2))
        guard let jpeg = WebPImageDecoder.displayableImageData(from: Self.webPSample) else { XCTFail(); return }
        XCTAssertFalse(WebPImageDecoder.isWebP(jpeg))
        XCTAssertNotNil(UIImage(data: jpeg))
    }

    func testNonWebPDataIsKeptAsIs() {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        XCTAssertFalse(WebPImageDecoder.isWebP(png))
        XCTAssertEqual(WebPImageDecoder.displayableImageData(from: png), png)
        XCTAssertNil(WebPImageDecoder.image(fromWebP: png))
        XCTAssertFalse(WebPImageDecoder.isWebP(Data("RIFF".utf8)))
    }

}
