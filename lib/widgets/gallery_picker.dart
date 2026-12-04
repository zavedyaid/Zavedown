import 'dart:io';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/history_store.dart';

/// Grid foto dari galeri dengan urutan pilih. Dipakai bersama oleh alat
/// kompres / konversi / GIF / slide studio, supaya tidak ada 4 peniru.
class GalleryPicker extends StatelessWidget {
  const GalleryPicker({
    super.key,
    required this.photos,
    required this.selected,
    required this.onToggle,
    this.emptyText = 'Belum ada foto di galeri',
  });

  final List<HistoryRecord> photos;

  /// Path terpilih, urut sesuai ketukan (slide/GIF memakai urutan ini).
  final List<String> selected;
  final ValueChanged<String> onToggle;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (photos.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 28),
        alignment: Alignment.center,
        child: Text(emptyText,
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 10.5,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 0.78,
      ),
      itemCount: photos.length,
      itemBuilder: (context, i) {
        final record = photos[i];
        final index = selected.indexOf(record.path);
        final chosen = index >= 0;
        final exists = File(record.path).existsSync();
        return GestureDetector(
          onTap: () => onToggle(record.path),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                  color: chosen
                      ? ZavColors.accent
                      : (dark ? ZavColors.darkInk : ZavColors.ink),
                  width: chosen ? 3 : 1.5),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (exists)
                  Image.file(File(record.path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, e, s) => _fallback(record))
                else
                  _fallback(record),
                if (!exists)
                  const Positioned(
                    right: 4,
                    top: 4,
                    child: Icon(Icons.error_outline,
                        size: 14, color: ZavColors.warn),
                  ),
                if (chosen)
                  Positioned(
                    left: 4,
                    top: 4,
                    child: Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      color: ZavColors.accent,
                      child: Text('${index + 1}',
                          style: const TextStyle(
                              fontFamily: 'DMMono',
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: Colors.white)),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    color: Colors.black54,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(record.sizeLabel,
                        maxLines: 1,
                        style: const TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 8,
                            color: Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _fallback(HistoryRecord record) => Container(
        color: ZavColors.muted,
        child: const Center(
          child: Icon(Icons.image_outlined, size: 22, color: ZavColors.accent),
        ),
      );
}
