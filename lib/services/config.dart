import 'package:shared_preferences/shared_preferences.dart';

/// Persisted app settings.
class AppConfig {
  AppConfig._(this._prefs);

  final SharedPreferences _prefs;

  /// Exposed so stores that share the same prefs file (history, queue) can
  /// persist alongside the settings.
  SharedPreferences get prefs => _prefs;

  static const _kApiEnabled = 'api_enabled';
  static const _kApiBase = 'api_base';
  static const _kApiKey = 'api_key';
  static const _kTheme = 'theme_mode'; // system | light | dark
  static const _kHistory = 'history';

  static Future<AppConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppConfig._(prefs);
  }

  /// Server fallback — used for platforms the on-device scrapers can't reach
  /// (notably YouTube) and as a second opinion when a scraper fails.
  bool get apiEnabled => _prefs.getBool(_kApiEnabled) ?? true;

  set apiEnabled(bool v) => _prefs.setBool(_kApiEnabled, v);

  String get apiBase => _prefs.getString(_kApiBase) ?? 'https://api.zavedya.id';

  set apiBase(String v) => _prefs.setString(_kApiBase, v.trim());

  String get apiKey => _prefs.getString(_kApiKey) ?? '';

  set apiKey(String v) => _prefs.setString(_kApiKey, v.trim());

  String get themeMode => _prefs.getString(_kTheme) ?? 'system';

  set themeMode(String v) => _prefs.setString(_kTheme, v);

  List<String> get history => _prefs.getStringList(_kHistory) ?? const [];

  Future<void> addHistory(String url) async {
    final list = [...history];
    list.remove(url);
    list.insert(0, url);
    await _prefs.setStringList(_kHistory, list.take(20).toList());
  }

  Future<void> clearHistory() => _prefs.remove(_kHistory);
}
