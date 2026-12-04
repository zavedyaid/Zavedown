import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/download_manager.dart';

/// Live view of the download queue — active tasks with progress, finished ones
/// with open / share / retry, and cancel for anything still running.
class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key, required this.manager});
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Unduhan',
                actions: [
                  IconSquare(icon: Icons.close, onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: manager,
                  builder: (context, _) {
                    final tasks = manager.tasks;
                    if (tasks.isEmpty) return _empty(dark);
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                      children: [
                        _summary(dark),
                        const SizedBox(height: 14),
                        for (final task in tasks)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _taskCard(context, task),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summary(bool dark) {
    final active = manager.activeCount;
    final done = manager.tasks.where((t) => t.status == TaskStatus.done).length;
    return Row(
      children: [
        Text(
          active > 0 ? '$active SEDANG JALAN' : 'ANTRIAN KOSONG',
          style: TextStyle(
              fontFamily: 'Anton',
              fontSize: 16,
              letterSpacing: 0.5,
              color: dark ? ZavColors.darkInk : ZavColors.ink),
        ),
        const Spacer(),
        if (active > 0)
          GestureDetector(
            onTap: manager.isPaused ? manager.resumeAll : manager.pauseAll,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(manager.isPaused ? 'LANJUT' : 'JEDA',
                  style: const TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: ZavColors.accent)),
            ),
          ),
        if (done > 0)
          GestureDetector(
            onTap: manager.clearFinished,
            child: const Text('BERSIHKAN',
                style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 11,
                    color: ZavColors.accent,
                    fontWeight: FontWeight.w500)),
          ),
      ],
    );
  }

  Widget _empty(bool dark) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.download_done_rounded, size: 42, color: ZavColors.accent),
          const SizedBox(height: 12),
          Text('Belum ada unduhan',
              style: TextStyle(
                  fontFamily: 'DMMono',
                  fontSize: 12,
                  color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
        ],
      ),
    );
  }

  Widget _taskCard(BuildContext context, DownloadTask task) {
    final p = task.progress;
    final icon = task.option.isAudio
        ? Icons.music_note
        : task.option.isImage
            ? Icons.image_outlined
            : Icons.videocam_outlined;

    final (String label, Color color) = task.isScheduled
        ? (
            'DIJADWALKAN '
                '${task.scheduledAt!.hour.toString().padLeft(2, '0')}:'
                '${task.scheduledAt!.minute.toString().padLeft(2, '0')}',
            ZavColors.accent
          )
        : switch (task.status) {
            TaskStatus.queued => ('MENUNGGU', ZavColors.mutedFg),
            // "Mengunduh audio" / "Menggabung suara" for a YouTube HD download.
            TaskStatus.downloading =>
              ((task.stage ?? 'Mengunduh').toUpperCase(), ZavColors.accent),
            TaskStatus.done => ('SELESAI', ZavColors.ok),
            TaskStatus.error => ('GAGAL', ZavColors.warn),
            TaskStatus.canceled => ('DIBATALKAN', ZavColors.mutedFg),
          };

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
                    Text(task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700, height: 1.3)),
                    const SizedBox(height: 3),
                    Text('${task.result.platform} · ${task.option.label} · $label',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: color)),
                  ],
                ),
              ),
              if (task.status == TaskStatus.error)
                NeoButton(label: 'Ulangi', small: true, onTap: () => manager.retry(task.id))
              else if (task.status == TaskStatus.done && task.path != null)
                NeoButton(
                  label: 'Buka',
                  icon: Icons.open_in_new,
                  filled: true,
                  small: true,
                  onTap: () => OpenFilex.open(task.path!),
                )
              else if (task.isActive)
                NeoButton(label: 'Batal', small: true, onTap: () => manager.cancel(task.id)),
            ],
          ),
          if (task.status == TaskStatus.downloading) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: p?.fraction,
              minHeight: 8,
              backgroundColor: ZavColors.accent.withValues(alpha: 0.15),
              valueColor: const AlwaysStoppedAnimation(ZavColors.accent),
            ),
            const SizedBox(height: 4),
            Text(
                '${p?.detailLine ?? '0 B'}'
                '${task.stage == null ? '' : ' · ${task.stage}'}',
                style: const TextStyle(fontFamily: 'DMMono', fontSize: 10)),
          ],
          if (task.status == TaskStatus.error && task.error != null) ...[
            const SizedBox(height: 8),
            Text(task.error!,
                style: const TextStyle(
                    fontFamily: 'DMMono', fontSize: 10.5, color: ZavColors.warn, height: 1.4)),
          ],
          if (task.status == TaskStatus.done && task.path != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                NeoButton(
                  label: 'Bagikan',
                  icon: Icons.share,
                  small: true,
                  onTap: () => Share.shareXFiles([XFile(task.path!)]),
                ),
                const SizedBox(width: 8),
                NeoButton(
                  label: 'Folder',
                  icon: Icons.folder,
                  small: true,
                  onTap: () => OpenFilex.open(Directory(task.path!).parent.path),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
