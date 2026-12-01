import 'package:shared_preferences/shared_preferences.dart';

/// Persisted app settings.
class AppConfig {
  AppConfig._(this._prefs);

  final SharedPreferences _prefs;

  /// Exposed so stores that share the same prefs file (history, queue) can
  /// persist alongside the settings.
  SharedPreferences get prefs => _prefs;

  static const _kTheme = 'theme_mode'; // system | light | dark
  static const _kHistory = 'history';
  static const _kLastUpdateCheck = 'last_update_check';
  static const _kDevNoticeSeen = 'dev_notice_seen';

  static Future<AppConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppConfig._(prefs);
  }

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

  /// Epoch millis of the last automatic update check (0 = never).
  int get lastUpdateCheck => _prefs.getInt(_kLastUpdateCheck) ?? 0;

  Future<void> markUpdateChecked() =>
      _prefs.setInt(_kLastUpdateCheck, DateTime.now().millisecondsSinceEpoch);

  /// Whether the "still in development" notice has been acknowledged.
  bool get devNoticeSeen => _prefs.getBool(_kDevNoticeSeen) ?? false;

  Future<void> markDevNoticeSeen() => _prefs.setBool(_kDevNoticeSeen, true);
}
