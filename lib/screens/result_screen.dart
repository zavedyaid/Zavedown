import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/config.dart';
import '../services/downloader.dart';

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key, required this.result, required this.config});
  final MediaResult result;
  final AppConfig config;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final _downloader = FileDownloader();
  int? _activeIndex;
  DownloadProgress? _progress;
  String? _savedPath;

  Future<void> _download(DownloadOption option, int index) async {
    if (_activeIndex != null) return;
    setState(() {
      _activeIndex = index;
      _progress = const DownloadProgress(0, 0);
      _savedPath = null;
    });
    try {
      final file = await _downloader.download(
        option,
        widget.result,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _activeIndex = null;
        _progress = null;
        _savedPath = file.path;
      });
      zavToast(context, 'Tersimpan: ${file.path.split('/').last}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _activeIndex = null;
        _progress = null;
      });
      zavToast(context, 'Gagal unduh: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final result = widget.result;

    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Hasil',
                actions: [
                  IconSquare(
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                  children: [
                    _preview(dark),
                    const SizedBox(height: 20),
                    Text(
                      result.title,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700, height: 1.35),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        NeoTag(
                          label: result.platform,
                          icon: Icons.public,
                          color: ZavColors.accent,
                          textColor: Colors.white,
                        ),
                        if (result.author != null && result.author!.isNotEmpty)
                          NeoTag(label: result.author!, icon: Icons.person),
                        if (result.durationLabel.isNotEmpty)
                          NeoTag(label: result.durationLabel, icon: Icons.timer),
                        NeoTag(label: 'via ${result.provider}', icon: Icons.bolt),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text('PILIH KUALITAS',
                        style: TextStyle(
                            fontFamily: 'Anton',
                            fontSize: 16,
                            letterSpacing: 0.5,
                            color: dark ? ZavColors.darkInk : ZavColors.ink)),
                    const SizedBox(height: 12),
                    for (var i = 0; i < result.downloads.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _downloadRow(result.downloads[i], i),
                      ),
                    if (_savedPath != null) _savedCard(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _preview(bool dark) {
    final result = widget.result;
    return NeoCard(
      padding: const EdgeInsets.all(0),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: result.thumbnail != null && result.thumbnail!.isNotEmpty
            ? Image.network(
                result.thumbnail!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _previewPlaceholder(dark),
              )
            : _previewPlaceholder(dark),
      ),
    );
  }

  Widget _previewPlaceholder(bool dark) {
    return Container(
      color: dark ? ZavColors.darkMuted : ZavColors.muted,
      child: const Center(
        child: Icon(Icons.movie_creation_outlined, size: 40, color: ZavColors.accent),
      ),
    );
  }

  Widget _downloadRow(DownloadOption option, int index) {
    final active = _activeIndex == index;
    final p = _progress;
    final icon = option.isAudio
        ? Icons.music_note
        : option.isImage
            ? Icons.image_outlined
            : Icons.videocam_outlined;

    return NeoCard(
      padding: const EdgeInsets.all(12),
      offset: ZavTheme.shadowBtn,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: ZavColors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(option.label,
                        style: const TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500)),
                    if (option.watermark)
                      const Text('ada watermark',
                          style: TextStyle(
                              fontFamily: 'DMMono', fontSize: 10, color: ZavColors.warn)),
                  ],
                ),
              ),
              NeoButton(
                label: active ? '…' : 'Unduh',
                icon: active ? null : Icons.download,
                filled: true,
                small: true,
                busy: active,
                onTap: active ? null : () => _download(option, index),
              ),
            ],
          ),
          if (active && p != null) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: p.fraction,
              minHeight: 8,
              backgroundColor: ZavColors.accent.withValues(alpha: 0.15),
              valueColor: const AlwaysStoppedAnimation(ZavColors.accent),
            ),
            const SizedBox(height: 4),
            Text('${p.receivedLabel} / ${p.totalLabel}',
                style: const TextStyle(fontFamily: 'DMMono', fontSize: 10)),
          ],
        ],
      ),
    );
  }

  Widget _savedCard() {
    final name = _savedPath!.split('/').last;
    return NeoCard(
      color: ZavColors.ok,
      borderColor: ZavColors.ink,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Text('TERSIMPAN',
                  style: TextStyle(
                      fontFamily: 'Anton',
                      color: Colors.white,
                      letterSpacing: 0.5)),
            ],
          ),
          const SizedBox(height: 8),
          Text(name,
              style: const TextStyle(fontFamily: 'DMMono', fontSize: 11, color: Colors.white)),
          const SizedBox(height: 12),
          Row(
            children: [
              NeoButton(
                label: 'Buka',
                icon: Icons.open_in_new,
                small: true,
                color: Colors.white,
                textColor: ZavColors.ink,
                onTap: () => OpenFilex.open(_savedPath!),
              ),
              const SizedBox(width: 10),
              NeoButton(
                label: 'Bagikan',
                icon: Icons.share,
                small: true,
                color: Colors.white,
                textColor: ZavColors.ink,
                onTap: () => Share.shareXFiles([XFile(_savedPath!)]),
              ),
              const SizedBox(width: 10),
              NeoButton(
                label: 'Folder',
                icon: Icons.folder,
                small: true,
                color: Colors.white,
                textColor: ZavColors.ink,
                onTap: () => OpenFilex.open(Directory(_savedPath!).parent.path),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
