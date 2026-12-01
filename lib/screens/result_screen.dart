import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/config.dart';
import '../services/download_manager.dart';
import 'queue_screen.dart';

class ResultScreen extends StatefulWidget {
  const ResultScreen({
    super.key,
    required this.result,
    required this.config,
    required this.manager,
  });
  final MediaResult result;
  final AppConfig config;
  final DownloadManager manager;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final Map<int, DownloadTask> _tasks = {};

  void _download(DownloadOption option, int index) {
    if (_tasks[index]?.isActive ?? false) return;
    final task = widget.manager.enqueue(widget.result, option);
    setState(() => _tasks[index] = task);
    zavToast(context, 'Masuk antrian unduhan');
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
                    icon: Icons.download_for_offline_outlined,
                    badge: widget.manager.activeCount,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => QueueScreen(manager: widget.manager)),
                    ),
                  ),
                  IconSquare(
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: widget.manager,
                  builder: (context, _) => ListView(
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
                    ],
                  ),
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
                errorBuilder: (_, e, s) => _previewPlaceholder(dark),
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
    final task = _tasks[index];
    final active = task?.isActive ?? false;
    final p = task?.progress;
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
              if (task?.status == TaskStatus.done && task?.path != null)
                Row(
                  children: [
                    NeoButton(
                      label: 'Buka',
                      icon: Icons.open_in_new,
                      small: true,
                      onTap: () => OpenFilex.open(task!.path!),
                    ),
                    const SizedBox(width: 8),
                    NeoButton(
                      label: 'Bagikan',
                      icon: Icons.share,
                      small: true,
                      onTap: () => Share.shareXFiles([XFile(task!.path!)]),
                    ),
                  ],
                )
              else if (task?.status == TaskStatus.error)
                NeoButton(
                  label: 'Ulangi',
                  small: true,
                  onTap: () => widget.manager.retry(task!.id),
                )
              else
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
          if (task?.status == TaskStatus.done && task?.path != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.check_circle, size: 14, color: ZavColors.ok),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Tersimpan · ${task!.path!.split('/').last}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'DMMono', fontSize: 10.5)),
                ),
              ],
            ),
          ],
          if (task?.status == TaskStatus.error && task?.error != null) ...[
            const SizedBox(height: 8),
            Text(task!.error!,
                style: const TextStyle(
                    fontFamily: 'DMMono', fontSize: 10.5, color: ZavColors.warn, height: 1.4)),
          ],
        ],
      ),
    );
  }
}
