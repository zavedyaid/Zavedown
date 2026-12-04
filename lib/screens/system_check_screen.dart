import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/http_client.dart';
import '../services/storage.dart';

/// Status satu pengecekan.
enum CheckState { pending, running, ok, fail }

class _Check {
  _Check(this.label);
  final String label;
  CheckState state = CheckState.pending;
  String detail = '';
}

/// "Cek sistem" — satu layar untuk memastikan jalur yang dipakai app masih
/// hidup: mirror update, pencarian Pinterest, Invidious, resolver scrape, dan
/// izin penyimpanan. Hasilnya bisa disalin untuk laporan bug.
class SystemCheckScreen extends StatefulWidget {
  const SystemCheckScreen({super.key});

  @override
  State<SystemCheckScreen> createState() => _SystemCheckScreenState();
}

class _SystemCheckScreenState extends State<SystemCheckScreen> {
  final List<_Check> _checks = [
    _Check('Server mirror (zavedown.zavedya.id)'),
    _Check('Manifest update /latest.json'),
    _Check('Pencarian Pinterest (mirror)'),
    _Check('YouTube — Invidious'),
    _Check('Resolver TikTok / IG (siputzx)'),
    _Check('Penyimpanan publik'),
    _Check('Koneksi internet'),
  ];

  bool _running = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      for (final c in _checks) {
        c
          ..state = CheckState.pending
          ..detail = '';
      }
    });

    Future<void> one(int i, Future<String> Function() body) async {
      setState(() => _checks[i].state = CheckState.running);
      try {
        final detail = await body();
        if (!mounted) return;
        setState(() {
          _checks[i]
            ..state = CheckState.ok
            ..detail = detail;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _checks[i]
            ..state = CheckState.fail
            ..detail = e.toString().replaceFirst('HttpError: ', '');
        });
      }
    }

    await one(0, () async {
      final res = await getUrl('$kZavedownWeb/healthz',
          timeout: const Duration(seconds: 10));
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return 'OK · versi ${json['version'] ?? '?'}';
    });
    await one(1, () async {
      final json = await getJson('$kZavedownWeb/latest.json',
          timeout: const Duration(seconds: 10));
      return 'v${json['versionName'] ?? '?'} (${json['versionCode'] ?? '?'})';
    });
    await one(2, () async {
      final json = await getJson(
          '$kZavedownWeb/pinterest/search?q=cat&kind=photo',
          timeout: const Duration(seconds: 12));
      final hits = (json['hits'] as List?)?.length ?? 0;
      if (hits == 0) throw 'balasan kosong';
      return '$hits hasil';
    });
    await one(3, () async {
      final res = await getUrl('$kInvidiousBase/api/v1/stats',
          timeout: const Duration(seconds: 10));
      if (res.statusCode >= 500) throw 'HTTP ${res.statusCode}';
      return 'HTTP ${res.statusCode}';
    });
    await one(4, () async {
      final uri = Uri.parse('$kScrapeApiBase/api/d/tiktok').replace(
          queryParameters: {'url': 'https://www.tiktok.com/@tiktok/video/1'});
      final res = await getUrl(uri.toString(),
          timeout: const Duration(seconds: 12));
      if (res.statusCode >= 500) throw 'HTTP ${res.statusCode}';
      return 'HTTP ${res.statusCode}';
    });
    await one(5, () async {
      final dir = await PublicStorage.downloadsDir(prompt: false);
      if (dir == null) {
        return 'Folder privat (izin "akses semua file" belum aktif)';
      }
      return dir.path;
    });
    await one(6, () async {
      final r = await InternetAddress.lookup('zavedown.zavedya.id')
          .timeout(const Duration(seconds: 8));
      if (r.isEmpty) throw 'DNS kosong';
      return r.first.address;
    });

    if (!mounted) return;
    setState(() => _running = false);
  }

  String get _report {
    final b = StringBuffer('ZaveDown · cek sistem\n');
    for (final c in _checks) {
      final tag = switch (c.state) {
        CheckState.ok => 'OK',
        CheckState.fail => 'GAGAL',
        CheckState.running => '…',
        CheckState.pending => '-',
      };
      b.writeln('[$tag] ${c.label}: ${c.detail}');
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final sub = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;
    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Cek Sistem',
                actions: [
                  IconSquare(icon: Icons.close, onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
                  children: [
                    Text(
                      'Ngecek jalur yang dipakai app. Kalau ada yang merah, '
                      'salin laporannya saat melaporkan bug.',
                      style: TextStyle(
                          fontFamily: 'DMMono', fontSize: 10.5, height: 1.5, color: sub),
                    ),
                    const SizedBox(height: 14),
                    NeoCard(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        children: [
                          for (var i = 0; i < _checks.length; i++) ...[
                            _row(_checks[i], line, sub),
                            if (i < _checks.length - 1) const Divider(height: 1),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: NeoButton(
                            label: _running ? 'Mengecek…' : 'Ulangi',
                            icon: Icons.refresh,
                            expand: true,
                            busy: _running,
                            onTap: _running ? null : _run,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: NeoButton(
                            label: 'Salin laporan',
                            icon: Icons.copy,
                            expand: true,
                            filled: true,
                            onTap: () {
                              zavCopy(context, _report);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(_Check c, Color line, Color sub) {
    final (icon, color) = switch (c.state) {
      CheckState.ok => (Icons.check_circle, const Color(0xFF2E9E6B)),
      CheckState.fail => (Icons.error, ZavColors.accent),
      CheckState.running => (Icons.hourglass_top, ZavColors.warn),
      CheckState.pending => (Icons.radio_button_unchecked, sub),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.label,
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: line)),
                if (c.detail.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(c.detail,
                        style: TextStyle(
                            fontFamily: 'DMMono', fontSize: 9.5, height: 1.4, color: sub)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
