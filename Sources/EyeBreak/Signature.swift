import AppKit
import ServiceManagement

/// What every arianjinx menubar app shares: the bundle id family, the login item, the end of the
/// menu, the About panel and the credit line. The same file ships in each app; change them together.
@MainActor
final class Signature: NSObject {
  static let shared = Signature()
  static let bundlePrefix = "me.arianpradana."
  static let site = URL(string: "https://arianpradana.me")!
  static let credit = "Made by arianjinx · arianpradana.me"

  /// The maker's menubar apps from left to right. Each one's icon comes back in this order after every login.
  static let menuBarOrder = ["dimmer", "eyebreak", "prayertime", "batterybar"]

  /// Only the packaged app may touch Login Items; `swift run` and test runners carry another bundle id.
  static var isPackaged: Bool { Bundle.main.bundleIdentifier?.hasPrefix(bundlePrefix) == true }

  /// The app's short id, `batterybar` for `me.arianpradana.batterybar`, or the process name outside the bundle.
  static var appID: String {
    let id = Bundle.main.bundleIdentifier ?? ""
    return id.hasPrefix(bundlePrefix) ? String(id.dropFirst(bundlePrefix.count)) : ProcessInfo.processInfo.processName.lowercased()
  }

  /// The app's one status item, saved under its app id so macOS puts it back in the same place.
  /// macOS keeps the spot as a distance from the right edge under "NSStatusItem Preferred Position <name>",
  /// and with none saved a new item lands left of the others, so login launch order would decide.
  /// The first run saves a spot from `menuBarOrder`; a Command-drag saves a new one, and this never overwrites it.
  func statusItem(length: CGFloat, defaults: UserDefaults = .standard) -> NSStatusItem {
    let name = Self.appID
    let key = "NSStatusItem Preferred Position \(name)"
    if let rank = Self.menuBarOrder.firstIndex(of: name), defaults.object(forKey: key) == nil {
      defaults.set(Double(300 + 10 * (Self.menuBarOrder.count - 1 - rank)), forKey: key)
    }
    let item = NSStatusBar.system.statusItem(withLength: length)
    item.autosaveName = name
    return item
  }

  private let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
  private let aboutItem = NSMenuItem(title: "", action: #selector(about), keyEquivalent: "")
  private let quitItem = NSMenuItem(title: "", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

  private override init() {
    super.init()
    let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ProcessInfo.processInfo.processName
    loginItem.target = self
    loginItem.isHidden = !Self.isPackaged
    aboutItem.title = "About \(name)"
    aboutItem.target = self
    quitItem.title = "Quit \(name)"
  }

  /// The end of every menu: a separator, the app's own Settings… if it has one, Start at Login,
  /// About, a separator and Quit. Returns the same items each call, so a menu may rebuild freely.
  func menuFooter(settings: NSMenuItem? = nil) -> [NSMenuItem] {
    refresh()
    for item in [loginItem, aboutItem, quitItem] { item.menu?.removeItem(item) }
    return [.separator()] + [settings].compactMap { $0 } + [loginItem, aboutItem, .separator(), quitItem]
  }

  /// Call when the menu opens, so the login checkmark matches System Settings.
  func refresh() { loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off }

  /// The packaged app adds itself to Login Items once; after that the menu toggle decides.
  func enableLoginOnFirstRun(_ defaults: UserDefaults = .standard) {
    let key = "loginItemConfigured"
    guard Self.isPackaged, !defaults.bool(forKey: key) else { return }
    setLogin(true)
    defaults.set(true, forKey: key)
  }

  /// The credit line at the bottom of a Settings window. Clicking it opens the site.
  func creditButton() -> NSButton {
    let button = NSButton(title: Self.credit, target: self, action: #selector(openSite))
    button.isBordered = false
    button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    button.contentTintColor = .secondaryLabelColor
    button.setAccessibilityLabel("Open arianpradana.me")
    return button
  }

  @objc private func toggleLogin() {
    setLogin(SMAppService.mainApp.status != .enabled)
    refresh()
  }

  private func setLogin(_ on: Bool) {
    do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {
      FileHandle.standardError.write(Data("login item: \(error)\n".utf8))
    }
  }

  @objc private func about() {
    let center = NSMutableParagraphStyle()
    center.alignment = .center
    let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    let credits = NSMutableAttributedString(
      string: "Made by arianjinx\n",
      attributes: [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: center])
    credits.append(NSAttributedString(
      string: "arianpradana.me", attributes: [.font: font, .link: Self.site, .paragraphStyle: center]))
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
  }

  @objc private func openSite() { NSWorkspace.shared.open(Self.site) }
}
