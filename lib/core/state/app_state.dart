import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../editing/tone_adjustments.dart';
import '../services/photo_data.dart';

/// Shared state used when the Presets tool hands a look off to the Pro Editor,
/// or when My Photos opens a saved photo directly in the Pro Editor.
class AppState {
  final ToneAdjustments? handoff;
  final String? handoffName;
  final double strength;
  final int handoffSerial;
  final PhotoData? handoffPhoto;
  const AppState({
    this.handoff,
    this.handoffName,
    this.strength = 1.0,
    this.handoffSerial = 0,
    this.handoffPhoto,
  });
}

class AppStateNotifier extends Notifier<AppState> {
  @override
  AppState build() => const AppState();

  void handoffToProEditor(ToneAdjustments preset, String name, double strength) {
    state = AppState(
      handoff: preset,
      handoffName: name,
      strength: strength,
      handoffSerial: state.handoffSerial + 1,
    );
  }

  /// Open a specific photo (from My Photos) in the Pro Tone Editor with a
  /// clean slate of adjustments.
  void handoffPhotoToProEditor(PhotoData photo) {
    state = AppState(handoffPhoto: photo, handoffSerial: state.handoffSerial + 1);
  }

  void clearHandoff() {
    state = AppState(handoffSerial: state.handoffSerial);
  }
}

final appStateProvider = NotifierProvider<AppStateNotifier, AppState>(AppStateNotifier.new);
