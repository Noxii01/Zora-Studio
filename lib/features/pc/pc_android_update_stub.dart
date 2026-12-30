import 'pc_android_update_models.dart';

/// Web / non-Android builds never run the Android updater.
bool pcAndroidUpdaterSupported() => false;

Future<PcAndroidRelease> pcAndroidFetchLatestRelease() async {
  throw const PcAndroidUpdateException('unknown');
}

Future<bool> pcAndroidOpenUrl(String url) async => false;
