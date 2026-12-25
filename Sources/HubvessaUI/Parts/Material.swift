// macOS's own blurred materials behind the toolbar, side list, panels and window. Reduce Transparency makes them solid by itself.
import SwiftUI
import AppKit

struct Glass: NSViewRepresentable {
    let material: NSVisualEffectView.Material, dark: Bool, awake: Bool
    func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); v.blendingMode = .behindWindow; updateNSView(v, context: context); return v }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material; v.state = awake ? .active : .followsWindowActiveState; v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
}
enum Surface { case window, bar, side, panel }
struct Backing: View {
    @Environment(\.pal) private var p
    @Environment(\.awake) private var awake
    let surface: Surface
    var body: some View {
        if p.native {
            let (material, tint, amount): (NSVisualEffectView.Material, Color, Double) = switch surface {
            case .window: (.underWindowBackground, p.win, p.dark ? 0.55 : 0.45)
            case .bar: (.titlebar, p.bar, p.dark ? 0.35 : 0.35)
            case .side: (.sidebar, p.dim, p.dark ? 0.2 : 0.2)
            case .panel: (.popover, p.card, p.dark ? 0.35 : 0.45)
            }
            ZStack { Glass(material: material, dark: p.dark, awake: awake); tint.opacity(amount) }.accessibilityHidden(true)
        } else { switch surface { case .window: p.win; case .bar: p.bar; case .side: p.dim; case .panel: p.card } }
    }
}
/// Gives the window itself the theme's appearance, so its buttons and menus match.
struct WindowLook: NSViewRepresentable {
    let dark: Bool
    final class Probe: NSView { var dark = true { didSet { apply() } }; override func viewDidMoveToWindow() { apply() }; func apply() { window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) } }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.dark = dark; return v }
    func updateNSView(_ v: Probe, context: Context) { if v.dark != dark { v.dark = dark } }
}
