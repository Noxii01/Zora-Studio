import 'pc_platform_stub.dart' if (dart.library.io) 'pc_platform_io.dart' as platform;

/// Layout decisions shared by the PC start screen and develop workspace.
///
/// The Windows/macOS/Linux/Web desktop build always keeps the full three-pane
/// Lightroom-style layout. On Android (and iOS) phones the same screens switch
/// to a touch layout: a compact header, a bottom tab bar (Photos / Presets /
/// Adjust) and panels that slide in below or beside the photo.
class PcLayout {
  PcLayout._();

  /// Tests only: force the mobile layout on or off regardless of the host OS.
  static bool? debugOverrideMobile;

  static bool get isMobilePlatform => debugOverrideMobile ?? platform.pcIsMobileOs();

  /// The develop workspace keeps its three fixed panes from this width up
  /// when there is also enough height for the panels.
  static const double desktopMinWidth = 1000;
  static const double desktopMinHeight = 600;

  /// The start screen's three columns need this much room to breathe.
  static const double startDesktopMinWidth = 900;
  static const double startDesktopMinHeight = 560;

  static bool useMobileWorkspace(double width, double height) =>
      isMobilePlatform && (width < desktopMinWidth || height < desktopMinHeight);

  static bool useMobileStart(double width, double height) =>
      isMobilePlatform && (width < startDesktopMinWidth || height < startDesktopMinHeight);

  /// Exports on phones are saved straight into the gallery ("Zora" album) via
  /// `gal`; on desktop the share/save fallback stays unchanged.
  static bool get exportToGallery => isMobilePlatform;
}
