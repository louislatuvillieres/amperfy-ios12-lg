import NotificationBanner
import AmperfyKit

class AmperfyBannerColors: BannerColorsProtocol {

    internal func color(for style: BannerStyle) -> UIColor {
        switch style {
        case .danger: return .red
        case .info:  return .appAccent
        case .customView: return .appAccent
        case .success: return .green
        case .warning: return .yellow
        }
    }

}

extension BannerStyle {
    
    static func from(logType: LogEntryType) -> BannerStyle {
        switch logType {
        case .apiError:
            return .danger
        case .error:
            return .danger
        case .info:
            return .info
        case .debug:
            return .info
        }
    }
    
}
