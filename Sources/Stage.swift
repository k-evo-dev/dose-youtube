import UIKit
import WebKit

/// La page affichée et, par-dessus, le petit lecteur.
/// Les pages ne quittent jamais cette vue : iOS couperait la vidéo.
final class Stage: UIView {
    var onRestore: () -> Void = {}
    var onClose: () -> Void = {}
    var onToggle: () -> Void = {}
    /// La vidéo du petit lecteur est en pause.
    var stopped = false { didSet { drawToggle() } }

    /// L'accueil se charge : des cartes vides le cachent, sous le petit lecteur.
    var waiting = false { didSet { if waiting != oldValue { drawWaiting() } } }
    private let skeleton = Skeleton()
    private var patience: DispatchWorkItem?

    private var main: WKWebView?
    private var mini: WKWebView?
    private let controls = UIView()
    private let toggle = UIButton(type: .system)
    private let close = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        controls.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(restoreTapped)))
        let down = UISwipeGestureRecognizer(target: self, action: #selector(closeTapped))
        down.direction = .down
        controls.addGestureRecognizer(down)
        controls.isAccessibilityElement = false
        for (button, action) in [(toggle, #selector(toggleTapped)), (close, #selector(closeTapped))] {
            button.tintColor = .white
            button.backgroundColor = UIColor.black.withAlphaComponent(0.55)
            button.layer.cornerRadius = 18
            button.addTarget(self, action: action, for: .touchUpInside)
            controls.addSubview(button)
        }
        close.setImage(Self.symbol("xmark"), for: .normal)
        close.accessibilityLabel = "Fermer le petit lecteur"
        drawToggle()
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    private static func symbol(_ name: String) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold))
    }

    func paint(background: UIColor, dark: Bool) { skeleton.paint(background: background, dark: dark) }

    private func drawWaiting() {
        patience?.cancel()
        if waiting {
            skeleton.alpha = 1
            skeleton.frame = bounds
            if let main { insertSubview(skeleton, aboveSubview: main) }
            // Si la page ne répond jamais, on la montre quand même.
            let end = DispatchWorkItem { [weak self] in self?.waiting = false }
            patience = end
            DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: end)
        } else {
            UIView.animate(withDuration: 0.25) {
                self.skeleton.alpha = 0
            } completion: { _ in
                if !self.waiting { self.skeleton.removeFromSuperview() }
            }
        }
    }

    private func drawToggle() {
        toggle.setImage(Self.symbol(stopped ? "play.fill" : "pause.fill"), for: .normal)
        toggle.accessibilityLabel = stopped ? "Lire" : "Pause"
    }

    func show(main newMain: WKWebView, mini newMini: WKWebView?) {
        let gone = [main, mini].compactMap { $0 }.filter { $0 !== newMain && $0 !== newMini }
        main = newMain
        mini = newMini
        if newMain.superview !== self {
            newMain.frame = bounds
            insertSubview(newMain, at: 0)
        }
        newMain.isUserInteractionEnabled = true
        newMini?.isUserInteractionEnabled = false
        controls.removeFromSuperview()
        if let newMini {
            stopped = false
            let cut = UIView(frame: newMini.bounds)
            cut.backgroundColor = .black
            newMini.mask = cut
            bringSubviewToFront(newMini)
            addSubview(controls)
        } else {
            // La page qui s'agrandit passe au-dessus de celle qui part.
            bringSubviewToFront(newMain)
        }
        if waiting { insertSubview(skeleton, aboveSubview: newMain) }
        let animated = window != nil && !UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: animated ? 0.28 : 0, delay: 0, options: .curveEaseOut) {
            self.place()
        } completion: { _ in
            gone.forEach { if $0 !== self.main, $0 !== self.mini { $0.removeFromSuperview() } }
            self.main?.mask = nil
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place()
    }

    private func place() {
        guard bounds.width > 0 else { return }
        skeleton.frame = bounds
        if let main {
            main.transform = .identity
            main.frame = bounds
            main.mask?.frame = bounds
            main.mask?.layer.cornerRadius = 0
        }
        guard let mini else { return }
        // La page garde sa taille : sinon YouTube rétrécit la vidéo. On n'en montre que le haut, réduit.
        let video = CGSize(width: bounds.width, height: (bounds.width * 9 / 16).rounded())
        let scale = min(bounds.width * 0.56, 260) / video.width
        let size = CGSize(width: video.width * scale, height: video.height * scale)
        // Au-dessus de la barre en verre : 26 sous elle, 60 de haut, 14 d'espace.
        let corner = CGPoint(x: bounds.width - 12 - size.width, y: max(0, bounds.height - 100 - size.height))
        mini.bounds = CGRect(origin: .zero, size: bounds.size)
        mini.center = CGPoint(x: corner.x + size.width / 2, y: corner.y + bounds.height * scale / 2)
        mini.transform = CGAffineTransform(scaleX: scale, y: scale)
        mini.mask?.frame = CGRect(origin: .zero, size: video)
        mini.mask?.layer.cornerRadius = 14 / scale
        controls.frame = CGRect(origin: corner, size: size)
        toggle.frame = CGRect(x: 6, y: 6, width: 36, height: 36)
        close.frame = CGRect(x: size.width - 42, y: 6, width: 36, height: 36)
    }

    @objc private func restoreTapped() { onRestore() }
    @objc private func closeTapped() { onClose() }
    @objc private func toggleTapped() { onToggle() }
}
