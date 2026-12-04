import 'dart:async';

import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'screens/home_screen.dart';
import 'services/config.dart';
import 'services/download_manager.dart';
import 'services/engine.dart';
import 'services/history_store.dart';
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AppConfig.load();
  final history = HistoryStore(config.prefs);
  final manager = DownloadManager(history: history, prefs: config.prefs);
  // Antrian + jadwal dari sesi sebelumnya dipulihkan sebelum UI tampil.
  unawaited(manager.restore());
  runApp(ZaveDownApp(config: config, history: history, manager: manager));
}

class ZaveDownApp extends StatefulWidget {
  const ZaveDownApp({
    super.key,
    required this.config,
    required this.history,
    required this.manager,
  });

  final AppConfig config;
  final HistoryStore history;
  final DownloadManager manager;

  @override
  State<ZaveDownApp> createState() => _ZaveDownAppState();
}

class _ZaveDownAppState extends State<ZaveDownApp> {
  late ThemeMode _mode;
  late final DownloadEngine _engine;

  @override
  void initState() {
    super.initState();
    _engine = DownloadEngine(teraboxCookie: widget.config.teraboxCookie);
    _mode = _parseMode(widget.config.themeMode);
  }

  ThemeMode _parseMode(String value) => switch (value) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  void _setMode(ThemeMode mode) {
    setState(() => _mode = mode);
    widget.config.themeMode = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZaveDown',
      debugShowCheckedModeBanner: false,
      theme: ZavTheme.light(),
      darkTheme: ZavTheme.dark(),
      themeMode: _mode,
      home: HomeScreen(
        config: widget.config,
        engine: _engine,
        history: widget.history,
        manager: widget.manager,
        themeMode: _mode,
        onThemeMode: _setMode,
      ),
    );
  }
}
