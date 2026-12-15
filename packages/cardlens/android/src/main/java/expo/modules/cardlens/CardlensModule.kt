package expo.modules.cardlens

import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition

class CardlensModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("Cardlens")

    View(CardlensView::class) {
      Events("onFrameRead")

      Prop("active") { view: CardlensView, active: Boolean? ->
        view.active = active ?: true
      }

      Prop("torch") { view: CardlensView, torch: Boolean? ->
        view.torch = torch ?: false
      }

      Prop("detectsDigits") { view: CardlensView, detects: Boolean? ->
        view.detectsDigits = detects ?: false
      }

      OnViewDestroys { view ->
        view.release()
      }
    }
  }
}
