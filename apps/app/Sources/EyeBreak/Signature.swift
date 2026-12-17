import AppKit
import ServiceManagement

/// What every arianjinx menubar app shares: the bundle id family, the login item, the end of the
/// menu, the About panel and the credit line. The same file ships in each app; change them together.
@MainActor
final class Signature: NSObject {
  static let shared = Signature()
  static let bundlePrefix = "me.arianpradana."
  static let site: URL = {
    guard let url = URL(string: "https://arianpradana.me") else { preconditionFailure("the site address is a fixed, valid URL") }
    return url
  }()
  static let credit = "Made by arianjinx · arianpradana.me"

  /// Only the packaged app may touch Login Items; `swift run` and test runners carry another bundle id.
  static var isPackaged: Bool { Bundle.main.bundleIdentifier?.hasPrefix(bundlePrefix) == true }

  /// The app's short id, `batterybar` for `me.arianpradana.batterybar`, or the process name outside the bundle.
  static var appID: String {
    let id = Bundle.main.bundleIdentifier ?? ""
    return id.hasPrefix(bundlePrefix) ? String(id.dropFirst(bundlePrefix.count)) : ProcessInfo.processInfo.processName.lowercased()
  }

  /// The app's one status item, saved under its app id so macOS keeps the spot a Command-drag or RoomyBar gives it.
  func statusItem(length: CGFloat) -> NSStatusItem {
    let item = NSStatusBar.system.statusItem(withLength: length)
    item.autosaveName = Self.appID
    return item
  }

  private static var name: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ProcessInfo.processInfo.processName
  }

  /// Each item gets its title when made: renaming a menu item loads the SF Symbol catalog, about 5 MB.
  private let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
  private let aboutItem = NSMenuItem(title: "About \(Signature.name)", action: #selector(about), keyEquivalent: "")
  private let quitItem = NSMenuItem(title: "Quit \(Signature.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

  private override init() {
    super.init()
    loginItem.target = self
    loginItem.isHidden = !Self.isPackaged
    aboutItem.target = self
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

  /// The standard panel only: its copyright line from Info.plist already names the maker and the site.
  @objc private func about() {
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: [:])
  }

  @objc private func openSite() { NSWorkspace.shared.open(Self.site) }
}
