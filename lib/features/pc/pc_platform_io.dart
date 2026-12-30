import 'dart:io' show Platform;

/// True on phone/tablet operating systems where the PC workspace needs the
/// touch layout (bottom tabs + panels).
bool pcIsMobileOs() => Platform.isAndroid || Platform.isIOS;
