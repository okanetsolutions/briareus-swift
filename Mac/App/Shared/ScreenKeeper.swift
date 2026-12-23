// Keeping a screen's model while another screen is pushed over it.
import Combine
import Foundation

/// A screen's model, kept while its screen is on the navigator's stack: the Windows client keeps a screen alive under the
/// one pushed over it (a conversation opened from it), so what was typed or picked there is still there on the way back.
/// The SwiftUI view is rebuilt on the way back; its model is not. Released (and `release` called) once the screen leaves the
/// stack.
@MainActor
final class ScreenKeeper<Model: AnyObject> {
    private let screen: Screen
    private var model: Model?
    private var watch: AnyCancellable?
    init(_ screen: Screen) { self.screen = screen }

    func obtain(_ make: () -> Model, release: @escaping @MainActor (Model) -> Void) -> Model {
        if let model { return model }
        let made = make()
        model = made
        watch = Navigator.stacksChanged.sink { [weak self] in
            // A step later: a page moving between windows (pop out, dock) is briefly on no stack, and keeps its model.
            DispatchQueue.main.async {
                guard let self, !Navigator.anyHas(self.screen), let kept = self.model else { return }
                self.model = nil
                self.watch = nil
                release(kept)
            }
        }
        return made
    }
}
