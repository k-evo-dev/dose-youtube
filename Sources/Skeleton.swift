import UIKit

/// Des cartes vides, le temps que les vidéos arrivent : image, photo de la chaîne et deux lignes de titre.
final class Skeleton: UIView {
    private let shine = CAGradientLayer()
    private let cards = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        shine.startPoint = CGPoint(x: 0, y: 0.5)
        shine.endPoint = CGPoint(x: 1, y: 0.5)
        shine.locations = [0, 0.5, 1]
        shine.mask = cards
        layer.addSublayer(shine)
        isAccessibilityElement = true
        accessibilityLabel = "Chargement des vidéos"
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    func paint(background: UIColor, dark: Bool) {
        backgroundColor = background
        let ink = dark ? UIColor.white : UIColor.black
        shine.colors = [0.09, 0.2, 0.09].map { ink.withAlphaComponent($0).cgColor }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath()
        let width = bounds.width
        var top: CGFloat = 16
        while width > 0, top < bounds.height {
            let image = CGRect(x: 12, y: top, width: width - 24, height: ((width - 24) * 9 / 16).rounded())
            path.append(UIBezierPath(roundedRect: image, cornerRadius: 14))
            let line = image.maxY + 12
            path.append(UIBezierPath(ovalIn: CGRect(x: 12, y: line, width: 36, height: 36)))
            path.append(UIBezierPath(roundedRect: CGRect(x: 60, y: line + 2, width: width - 84, height: 13), cornerRadius: 6.5))
            path.append(UIBezierPath(roundedRect: CGRect(x: 60, y: line + 22, width: width * 0.45, height: 13), cornerRadius: 6.5))
            top = line + 60
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shine.frame = bounds
        cards.frame = bounds
        cards.path = path.cgPath
        CATransaction.commit()
    }

    /// Un reflet passe sur les cartes, sauf si « Réduire les animations » est activé.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let move = CABasicAnimation(keyPath: "locations")
        move.fromValue = [-1, -0.5, 0]
        move.toValue = [1, 1.5, 2]
        move.duration = 1.4
        move.repeatCount = .infinity
        move.isRemovedOnCompletion = false
        shine.add(move, forKey: "reflet")
    }
}
