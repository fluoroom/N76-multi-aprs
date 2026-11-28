// SharedPreferences-backed configuration and crash-recovery snapshot.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../app/app_config.dart';
import '../radio/radio_models.dart';

class ConfigStore {
  static const _configKey = 'app_config_v1';
  static const _snapshotKey = 'radio_snapshot_v1';
  static const _sessionKey = 'session_active_v1';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<AppConfig> loadConfig() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_configKey);
    if (raw == null || raw.isEmpty) return const AppConfig();
    try {
      return AppConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppConfig();
    }
  }

  Future<void> saveConfig(AppConfig config) async {
    final prefs = await _prefs;
    await prefs.setString(_configKey, jsonEncode(config.toJson()));
  }

  Future<RadioSnapshot?> loadSnapshot() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_snapshotKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return RadioSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSnapshot(RadioSnapshot? snapshot) async {
    final prefs = await _prefs;
    if (snapshot == null) {
      await prefs.remove(_snapshotKey);
      await prefs.setBool(_sessionKey, false);
      return;
    }
    await prefs.setString(_snapshotKey, jsonEncode(snapshot.toJson()));
    await prefs.setBool(_sessionKey, true);
  }

  Future<bool> hasUncleanSession() async {
    final prefs = await _prefs;
    return prefs.getBool(_sessionKey) ?? false;
  }

  Future<void> clearSessionFlag() async {
    final prefs = await _prefs;
    await prefs.setBool(_sessionKey, false);
  }
}
