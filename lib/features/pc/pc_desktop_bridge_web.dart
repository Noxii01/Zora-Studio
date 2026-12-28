import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Electron preload bridge (`pc/preload.js`).
extension type _DesktopApi(JSObject _) implements JSObject {
  external bool takeCloseRequest();
  external void closeNow();
  external String? chooseExportFolder();
  external bool writeExportFile(String name, String base64, String subfolder);
}

/// Web / Electron implementation of the desktop bridge (close handshake +
/// automatic-update state).
///
/// * Under Electron the preload exposes `window.zoraDesktop`: the main process
///   intercepts the window close and sets a flag the workspace polls (a plain
///   flag avoids invoking Dart closures from the isolated preload world). The
///   same bridge exposes the latest update snapshot, which this class polls and
///   forwards to `PcUpdates`.
/// * In a plain browser tab a `beforeunload` guard warns before leaving when
///   there is unsaved work, and no automatic updates exist.
class PcDesktopBridge {
  PcDesktopBridge._();
  static final PcDesktopBridge instance = PcDesktopBridge._();

  static bool _dirty = false;
  static bool _inited = false;
  static Timer? _poll;

  /// Handler called when Electron asks to close; `null` closes right away.
  void Function()? onCloseRequested;

  JSObject? _api() {
    try {
      final api = globalContext.getProperty<JSAny?>('zoraDesktop'.toJS);
      if (api != null) return api as JSObject;
    } catch (_) {}
    return null;
  }

  void init() {
    if (_inited) return;
    _inited = true;
    final api = _api();
    if (api != null) {
      // Electron: the main process intercepts the window close and asks the
      // workspace through this flag. No beforeunload guard here — Chromium
      // would otherwise silently veto the window close after "Save & close".
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(milliseconds: 200), (_) {
        try {
          if (!_DesktopApi(api).takeCloseRequest()) return;
        } catch (_) {
          return;
        }
        final h = onCloseRequested;
        if (h != null) {
          h();
        } else {
          closeNow();
        }
      });
      return;
    }
    // Plain browser tab: warn before leaving with unsaved work.
    try {
      globalContext.callMethod(
        'addEventListener'.toJS,
        'beforeunload'.toJS,
        ((JSAny? event) {
          if (!_dirty) return;
          try {
            (event as JSObject?)?.setProperty('returnValue'.toJS, 'x'.toJS);
          } catch (_) {}
        }).toJS,
      );
    } catch (_) {}
  }

  /// Tells Electron to really close the window now.
  void closeNow() {
    _dirty = false;
    final api = _api();
    if (api != null) {
      try {
        _DesktopApi(api).closeNow();
      } catch (_) {}
      return;
    }
    try {
      globalContext.callMethod('close'.toJS);
    } catch (_) {}
  }

  /// Latest automatic-update snapshot from Electron, or `null` in a browser.
  Map<String, dynamic>? getUpdateState() {
    final api = _api();
    if (api == null) return null;
    try {
      final res = api.callMethod<JSAny?>('getUpdateState'.toJS);
      if (res == null) return null;
      final dart = res.dartify();
      if (dart is Map) {
        return {for (final e in dart.entries) e.key.toString(): e.value};
      }
    } catch (_) {}
    return null;
  }

  /// Asks Electron to check GitHub Releases for a newer version.
  void checkForUpdates() => _invoke('checkForUpdates');

  /// Asks Electron to quit and install the downloaded update.
  void installUpdate() => _invoke('installUpdate');

  void _invoke(String method) {
    final api = _api();
    if (api == null) return;
    try {
      api.callMethod<JSAny?>(method.toJS);
    } catch (_) {}
  }

  /// Electron: opens the native folder picker for a batch export and returns
  /// the chosen directory (`null` in a browser tab or when cancelled).
  String? chooseExportFolder() {
    final api = _api();
    if (api == null) return null;
    try {
      final res = _DesktopApi(api).chooseExportFolder();
      return res == null || res.isEmpty ? null : res;
    } catch (_) {
      return null;
    }
  }

  /// Electron: writes one base64 export file into [chooseExportFolder]'s
  /// folder, or into [subfolder] inside it when non-empty (created on demand).
  /// Returns false when no folder is available or writing failed.
  bool writeExportFile(String name, String base64, [String subfolder = '']) {
    final api = _api();
    if (api == null) return false;
    try {
      return _DesktopApi(api).writeExportFile(name, base64, subfolder);
    } catch (_) {
      return false;
    }
  }

  /// Simulates a window-close request (same path as the Electron IPC event).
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

  int get debugCloseCalls => 0;

  void debugReset() {
    _dirty = false;
    onCloseRequested = null;
  }
}
