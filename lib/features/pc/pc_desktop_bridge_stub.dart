/// Non-web stub of the desktop close bridge (used by mobile builds and by
/// `flutter test`). It exposes the same API as the web implementation and
/// records close requests so widget tests can drive the flow.
class PcDesktopBridge {
  PcDesktopBridge._();
  static final PcDesktopBridge instance = PcDesktopBridge._();

  static int _debugCloseCalls = 0;
  static int _debugCheckUpdateCalls = 0;
  static int _debugInstallUpdateCalls = 0;
  static bool _dirty = false;
  static Map<String, dynamic>? _debugUpdateState;
  static String? _debugExportFolder;
  static final Map<String, String> _debugExportFiles = {};
  static final Map<String, String> _debugExportSubfolders = {};

  /// Handler called when the host window asks to close; `null` closes right away.
  void Function()? onCloseRequested;

  /// Hooked once from `main()`; a no-op outside the browser.
  void init() {}

  /// Asks the host window to close for real.
  void closeNow() => _debugCloseCalls++;

  /// Simulates the OS / Electron window-close request (tests & stub only).
  void simulateCloseRequest() {
    final h = onCloseRequested;
    if (h != null) {
      h();
    } else {
      closeNow();
    }
  }

  void setDirty(bool dirty) => _dirty = dirty;
  bool get isDirty => _dirty;

  /// Latest automatic-update state (`null` when no desktop host is attached).
  Map<String, dynamic>? getUpdateState() => _debugUpdateState;

  /// Asks the host to check GitHub Releases for a newer version.
  void checkForUpdates() => _debugCheckUpdateCalls++;

  /// Asks the host to quit and install the downloaded update.
  void installUpdate() => _debugInstallUpdateCalls++;

  /// Folder chosen for a batch export (Electron: native folder picker;
  /// `null` when unavailable, e.g. in a browser tab).
  String? chooseExportFolder() => _debugExportFolder;

  /// Writes one base64-encoded export into the chosen folder, optionally into
  /// a [subfolder] inside it.
  bool writeExportFile(String name, String base64, [String subfolder = '']) {
    if (_debugExportFolder == null) return false;
    _debugExportFiles[name] = base64;
    _debugExportSubfolders[name] = subfolder;
    return true;
  }

  int get debugCloseCalls => _debugCloseCalls;
  int get debugUpdateCheckCalls => _debugCheckUpdateCalls;
  int get debugUpdateInstallCalls => _debugInstallUpdateCalls;
  Map<String, String> get debugExportFiles => Map.unmodifiable(_debugExportFiles);
  Map<String, String> get debugExportSubfolders => Map.unmodifiable(_debugExportSubfolders);
  String? get debugExportFolder => _debugExportFolder;

  /// Tests: pretend the native folder picker returned [folder].
  void debugSetExportFolder(String? folder) => _debugExportFolder = folder;

  /// Feeds a fake update state into the stub (tests & stub only).
  void debugSetUpdateState(Map<String, dynamic>? state) {
    _debugUpdateState = state;
  }

  void debugReset() {
    _debugCloseCalls = 0;
    _debugCheckUpdateCalls = 0;
    _debugInstallUpdateCalls = 0;
    _dirty = false;
    _debugUpdateState = null;
    _debugExportFolder = null;
    _debugExportFiles.clear();
    _debugExportSubfolders.clear();
    onCloseRequested = null;
  }
}
