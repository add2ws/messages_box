import 'package:shared_preferences/shared_preferences.dart';

class SettingsStore {
  SettingsStore(this._prefs);

  static const String defaultApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static const _keyApiBaseUrl = 'api_base_url';
  static const _keyApiToken = 'api_token';
  static const _keyBroadcastSubscribed = 'broadcast_subscribed';
  static const _keyFcmToken = 'fcm_token';

  final SharedPreferences _prefs;

  static Future<SettingsStore> create() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsStore(prefs);
  }

  String get apiBaseUrl {
    final stored = _prefs.getString(_keyApiBaseUrl);
    if (stored != null && stored.trim().isNotEmpty) {
      return normalizeBaseUrl(stored);
    }
    return normalizeBaseUrl(defaultApiBaseUrl);
  }

  Future<void> setApiBaseUrl(String value) async {
    final normalized = normalizeBaseUrl(value);
    await _prefs.setString(_keyApiBaseUrl, normalized);
  }

  String get apiToken => (_prefs.getString(_keyApiToken) ?? '').trim();

  Future<void> setApiToken(String value) async {
    await _prefs.setString(_keyApiToken, value.trim());
  }

  bool get broadcastSubscribed => _prefs.getBool(_keyBroadcastSubscribed) ?? true;

  Future<void> setBroadcastSubscribed(bool value) async {
    await _prefs.setBool(_keyBroadcastSubscribed, value);
  }

  String get fcmToken => _prefs.getString(_keyFcmToken) ?? '';

  Future<void> setFcmToken(String value) async {
    await _prefs.setString(_keyFcmToken, value);
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}
