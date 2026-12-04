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
  static const _kDevNoticeAt = 'dev_notice_at';
  static const _kTeraboxCookie = 'terabox_cookie';
  static const _kSlidesVideo = 'slides_to_video';
  static const _kStoragePrompt = 'storage_prompt_done';
  static const _kSearches = 'recent_searches';
  static const _kAutoClip = 'auto_clipboard';
  static const _kDefaultQuality = 'default_quality';
  static const _kMaxParallel = 'max_parallel';
  static const _kQueuePaused = 'queue_paused';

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

  /// Pencarian terakhir (maks 12) — chip di layar cari supaya tidak perlu
  /// mengetik ulang kata kunci yang sama.
  List<String> get recentSearches =>
      _prefs.getStringList(_kSearches) ?? const [];

  Future<void> addSearch(String query) async {
    final q = query.trim();
    if (q.length < 2) return;
    final list = [...recentSearches]..removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    list.insert(0, q);
    await _prefs.setStringList(_kSearches, list.take(12).toList());
  }

  Future<void> clearSearches() => _prefs.remove(_kSearches);

  /// Epoch millis of the last automatic update check (0 = never).
  int get lastUpdateCheck => _prefs.getInt(_kLastUpdateCheck) ?? 0;

  Future<void> markUpdateChecked() =>
      _prefs.setInt(_kLastUpdateCheck, DateTime.now().millisecondsSinceEpoch);

  /// Whether the "still in development" notice has been acknowledged.
  bool get devNoticeSeen => _prefs.getBool(_kDevNoticeSeen) ?? false;

  Future<void> markDevNoticeSeen() => _prefs.setBool(_kDevNoticeSeen, true);

  /// Popup pengembangan maksimal sekali per 24 jam, bukan tiap app dibuka.
  /// Instalasi lama yang cuma punya flag `dev_notice_seen` tidak perlu lihat
  /// lagi; instalasi baru (dua-duanya kosong) langsung lihat sekali.
  bool get devNoticeDue {
    final last = _prefs.getInt(_kDevNoticeAt) ?? 0;
    if (last == 0) return !devNoticeSeen;
    final age = DateTime.now().millisecondsSinceEpoch - last;
    return age >= const Duration(hours: 24).inMilliseconds;
  }

  Future<void> markDevNoticeShown() async {
    await _prefs.setInt(_kDevNoticeAt, DateTime.now().millisecondsSinceEpoch);
    await _prefs.setBool(_kDevNoticeSeen, true);
  }

  /// Optional TeraBox account cookie (`ndus=…`). TeraBox refuses anonymous
  /// downloads, so this is what turns its support from metadata into a file.
  String get teraboxCookie => _prefs.getString(_kTeraboxCookie) ?? '';

  Future<void> setTeraboxCookie(String value) async {
    final v = value.trim();
    if (v.isEmpty) {
      await _prefs.remove(_kTeraboxCookie);
    } else {
      await _prefs.setString(_kTeraboxCookie, v);
    }
  }

  /// Seconds each photo is shown when a slide post is rendered into a video.
  int get slideSeconds => _prefs.getInt(_kSlidesVideo) ?? 2;

  Future<void> setSlideSeconds(int value) =>
      _prefs.setInt(_kSlidesVideo, value.clamp(1, 10));

  /// User sudah pernah ditanya izin simpan waktu app dibuka. Setelah menekan
  /// "Nanti" jangan ditanya tiap buka — tombol di Pengaturan tetap ada.
  bool get storagePromptDone => _prefs.getBool(_kStoragePrompt) ?? false;

  Future<void> markStoragePromptDone() => _prefs.setBool(_kStoragePrompt, true);

  /// Cek clipboard otomatis waktu app dibuka. Bisa dimatikan kalau user tidak
  /// mau app membaca clipboard — chip "ada link" lalu tidak muncul.
  bool get autoClipboard => _prefs.getBool(_kAutoClip) ?? true;

  Future<void> setAutoClipboard(bool value) => _prefs.setBool(_kAutoClip, value);

  /// Pilihan kualitas awal di layar hasil: `auto` (HD bersih), `best`, `hd`,
  /// `sd`, `audio`, atau label kualitas persis dari provider.
  String get defaultQuality => _prefs.getString(_kDefaultQuality) ?? 'auto';

  Future<void> setDefaultQuality(String value) =>
      _prefs.setString(_kDefaultQuality, value);

  /// Berapa unduhan yang boleh jalan bersamaan (1–3). Antrian tetap FIFO.
  int get maxParallel => (_prefs.getInt(_kMaxParallel) ?? 1).clamp(1, 3);

  Future<void> setMaxParallel(int value) =>
      _prefs.setInt(_kMaxParallel, value.clamp(1, 3));

  /// Jeda antrian bertahan setelah app ditutup, supaya tidak tiba-tiba lanjut
  /// mengunduh di kuota user.
  bool get queuePaused => _prefs.getBool(_kQueuePaused) ?? false;

  Future<void> setQueuePaused(bool value) =>
      _prefs.setBool(_kQueuePaused, value);
}
