import 'package:flutter/services.dart';

/// Jembatan share sheet + shortcut ikon Android.
///
/// Android mengirim teks lewat channel `id.zavedya.zavedown/share`; kalau
/// aplikasi dibuka dari share sheet, teksnya sudah menunggu dan diambil dengan
/// [take] saat layar utama siap — jadi tidak ada intent yang hilang.
class ShareIntake {
  ShareIntake._();

  static const _channel = MethodChannel('id.zavedya.zavedown/share');

  /// Dipanggil sekali di awal app. [onText] menerima link yang dibagikan,
  /// [onShortcut] menerima id shortcut ("paste" / "search" / "queue").
  static void listen({
    required void Function(String text) onText,
    required void Function(String id) onShortcut,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'sharedText':
          final text = call.arguments?.toString() ?? '';
          if (text.trim().isNotEmpty) onText(text);
        case 'shortcut':
          final id = call.arguments?.toString() ?? '';
          if (id.isNotEmpty) onShortcut(id);
      }
      return null;
    });
  }

  /// Teks/shortcut yang masuk sebelum UI siap. Sekali pakai.
  static Future<({String? text, String? shortcut})> take() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('take');
      return (
        text: raw?['text']?.toString(),
        shortcut: raw?['shortcut']?.toString(),
      );
    } catch (_) {
      return (text: null, shortcut: null);
    }
  }
}
