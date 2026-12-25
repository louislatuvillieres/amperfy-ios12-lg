import Foundation

class StringHasher {

    private static func md5(dataString: String) -> Data {
        let length = Int(CC_MD5_DIGEST_LENGTH)
        let messageData = dataString.data(using:.utf8)!
        var digestData = Data(count: length)

        _ = digestData.withUnsafeMutableBytes { digestBytes -> UInt8 in
            messageData.withUnsafeBytes { messageBytes -> UInt8 in
                if let messageBytesBaseAddress = messageBytes.baseAddress, let digestBytesBlindMemory = digestBytes.bindMemory(to: UInt8.self).baseAddress {
                    let messageLength = CC_LONG(messageData.count)
                    CC_MD5(messageBytesBaseAddress, messageLength, digestBytesBlindMemory)
                }
                return 0
            }
        }
        return digestData
    }
    
    static func md5Hex(dataString: String) -> String {
        return md5(dataString: dataString).map { String(format: "%02hhx", $0) }.joined()
    }
    
}
