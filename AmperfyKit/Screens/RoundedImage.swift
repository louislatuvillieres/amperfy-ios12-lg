import UIKit

public class RoundedImage: UIImageView {
    
    public static let cornerRadius: CGFloat = 5.0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        configureStyle()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        configureStyle()
    }
    
    func configureStyle() {
        layer.cornerRadius = Self.cornerRadius
        layer.masksToBounds = true
    }
    
}
