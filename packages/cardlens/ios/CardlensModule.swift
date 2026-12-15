import ExpoModulesCore

public final class CardlensModule: Module {
  public func definition() -> ModuleDefinition {
    Name("Cardlens")

    View(CardlensView.self) {
      Events("onFrameRead")

      Prop("active") { (view: CardlensView, active: Bool?) in
        view.setActive(active ?? true)
      }

      Prop("torch") { (view: CardlensView, torch: Bool?) in
        view.setTorch(torch ?? false)
      }

      Prop("detectsDigits") { (view: CardlensView, detects: Bool?) in
        view.setDetectsDigits(detects ?? false)
      }
    }
  }
}
