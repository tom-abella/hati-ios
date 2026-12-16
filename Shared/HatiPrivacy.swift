import Foundation
import AppIntents
import WidgetKit

/// Privacy helpers for widget amounts. Toggling the hidden flag masks every amount shown on
/// the widgets ("₱••••") until it is toggled back. Amounts stay intact in the stored data.
/// Separate flags: widget mask (`hati.privacy.hidden`) lives on widgets; the in-app eye
/// button uses `hati.privacy.appHidden` via `HatiFormat.money`/`signedMoney`.
enum HatiPrivacy {
    static var isHidden: Bool { HatiStore.privacyHidden() }

    static func money(_ centavos: Int, decimals: Bool = true) -> String {
        isHidden ? "₱••••" : HatiFormat.rawMoney(centavos, decimals: decimals)
    }

    static func signedMoney(_ centavos: Int, decimals: Bool = true) -> String {
        isHidden ? "₱••••" : HatiFormat.rawSignedMoney(centavos, decimals: decimals)
    }
}

/// The "secret" widget button: tapping the small Hati logo on a widget toggles hidden amounts.
/// Also available in Shortcuts as "Toggle Hati Widget Privacy".
struct HatiTogglePrivacyIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Hati Widget Privacy"
    static var description = IntentDescription("Masks or reveals the amounts shown on Hati widgets. Tap the small Hati logo on a widget to toggle.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let hidden = HatiStore.togglePrivacyHidden()
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "\(hidden ? "Widget amounts hidden." : "Widget amounts visible.")")
    }
}
