import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Offline-first document store backed by SharedPreferences
/// (localStorage on Web, NSUserDefaults / SharedPreferences on iOS & Android).
class LocalStore {
  LocalStore._();
  static SharedPreferences? _prefs;

  static const kCustomPresets = 'fotografia.custom_presets';
  static const kSavedLocations = 'fotografia.saved_locations';
  static const kSavedWatermarks = 'fotografia.saved_watermarks';
  static const kGridPlanner = 'fotografia.grid_planner';
  static const kWallFavorites = 'fotografia.wall_favorites';

  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      _prefs = null;
    }
  }

  static bool get ready => _prefs != null;

  static String? getString(String key) => _prefs?.getString(key);
  static Future<void> setString(String key, String value) async {
    await _prefs?.setString(key, value);
  }

  static Future<void> remove(String key) async {
    try {
      await _prefs?.remove(key);
    } catch (_) {}
  }

  static List<Map<String, dynamic>> getJsonList(String key) {
    final raw = _prefs?.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<void> setJsonList(String key, List<Map<String, dynamic>> items) async {
    await _prefs?.setString(key, jsonEncode(items));
  }

  static Map<String, dynamic>? getJsonMap(String key) {
    final raw = _prefs?.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static Future<void> setJsonMap(String key, Map<String, dynamic> value) async {
    await _prefs?.setString(key, jsonEncode(value));
  }

  static Future<void> addToList(String key, Map<String, dynamic> item, {int max = 40}) async {
    final list = getJsonList(key);
    list.insert(0, item);
    if (list.length > max) list.removeRange(max, list.length);
    await setJsonList(key, list);
  }

  static Future<void> removeAt(String key, int index) async {
    final list = getJsonList(key);
    if (index >= 0 && index < list.length) {
      list.removeAt(index);
      await setJsonList(key, list);
    }
  }
}
