import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/poster.dart';

/// Ukuran kanvas poster — IKUT rasio fotonya (9:16, 1:1, 4:5, 16:9, ...).
///
/// Kanvas selalu digambar pada ukuran "desain" (maks 1080 di sisi pendek,
/// 1920 di sisi panjang); preview di layar tinggal di-FittedBox, dan hasil PNG
/// diambil pada ukuran desain itu juga.
class PosterCanvas {
  const PosterCanvas(this.width, this.height);

  final int width;
  final int height;

  static const baseWidth = 1080;
  static const baseHeight = 1920;

  static const ratios = <List<int>>[
    [9, 16],
    [3, 5],
    [2, 3],
    [3, 4],
    [4, 5],
    [1, 1],
    [5, 4],
    [4, 3],
    [3, 2],
    [16, 9],
  ];

  factory PosterCanvas.forRatio(double aspect) {
    if (!(aspect > 0) || !aspect.isFinite) {
      return const PosterCanvas(baseWidth, baseHeight);
    }
    var r = aspect;
    for (final pair in ratios) {
      final c = pair[0] / pair[1];
      if ((aspect - c).abs() / c < 0.045) {
        r = c;
        break;
      }
    }
    int w;
    int h;
    if (r <= 1) {
      w = baseWidth;
      h = (w / r).round();
      if (h > baseHeight) {
        h = baseHeight;
        w = (h * r).round();
      }
    } else {
      h = baseWidth;
      w = (h * r).round();
      if (w > baseHeight) {
        w = baseHeight;
        h = (w / r).round();
      }
    }
    return PosterCanvas(w - (w % 2), h - (h % 2));
  }

  double get aspect => width / height;

  /// Skala kartu: kanvas 1080x1920 = 1.0.
  double get k => min(width / baseWidth, height / baseHeight);

  /// Label rasio yang paling dekat ("9:16", "1:1", ...).
  String get label {
    var best = ratios.first;
    var bestD = double.infinity;
    for (final pair in ratios) {
      final d = (aspect - pair[0] / pair[1]).abs();
      if (d < bestD) {
        bestD = d;
        best = pair;
      }
    }
    return '${best[0]}:${best[1]}';
  }
}

/// Posisi kartu sebagai pecahan lebar/tinggi kanvas (acuan kanvas 9:16).
class PosterPose {
  const PosterPose(this.fx, this.fy, this.yaw, this.pitch, this.roll, this.scale);
  final double fx;
  final double fy;
  final double yaw;
  final double pitch;
  final double roll;
  final double scale;
}

const posterPoses = <PosterPose>[
  PosterPose(274 / 1080, 494 / 1920, -18, -4, 4, 0.82),
  PosterPose(842 / 1080, 434 / 1920, 18, -4, -3, 0.84),
  PosterPose(258 / 1080, 1216 / 1920, -18, 5, 3, 0.82),
  PosterPose(850 / 1080, 1241 / 1920, 18, 5, -4, 0.84),
];

/// Penyesuaian satu kartu: geser (x, y), kedalaman/zoom (z), dan kemiringan.
/// Semua pakai satuan pecahan kanvas supaya tetap proporsional di rasio apa pun.
class PosterAdjust {
  const PosterAdjust({
    this.dx = 0,
    this.dy = 0,
    this.dz = 0,
    this.rotX = 0,
    this.rotY = 0,
    this.rotZ = 0,
  });

  /// Geser kiri/kanan & atas/bawah (pecahan lebar/tinggi kanvas).
  final double dx;
  final double dy;

  /// Sumbu Z: negatif = lebih jauh (kartu mengecil), positif = lebih dekat.
  final double dz;

  /// Derajat tambahan per sumbu.
  final double rotX;
  final double rotY;
  final double rotZ;

  bool get isDefault =>
      dx == 0 && dy == 0 && dz == 0 && rotX == 0 && rotY == 0 && rotZ == 0;

  PosterAdjust copyWith({
    double? dx,
    double? dy,
    double? dz,
    double? rotX,
    double? rotY,
    double? rotZ,
  }) =>
      PosterAdjust(
        dx: dx ?? this.dx,
        dy: dy ?? this.dy,
        dz: dz ?? this.dz,
        rotX: rotX ?? this.rotX,
        rotY: rotY ?? this.rotY,
        rotZ: rotZ ?? this.rotZ,
      );
}

/// Poster jadi: foto + 4 kartu pemutar musik 3D, plus (opsional) karakter yang
/// bisa menimpa kartu — atau sebaliknya, kartunya yang menimpa karakter.
/// Widget murni (tanpa I/O) supaya bisa dites.
class PosterComposer extends StatelessWidget {
  const PosterComposer({
    super.key,
    required this.photo,
    required this.tracks,
    required this.canvas,
    this.character,
    this.adjusts = const [PosterAdjust(), PosterAdjust(), PosterAdjust(), PosterAdjust()],
    this.cardsOnTop = false,
    this.darken = 0.10,
  });

  final Uint8List photo;

  /// PNG transparan (potongan orang). Default: kartu digambar DI BELAKANGNYA
  /// ([cardsOnTop] false); set true kalau kartu mau menimpa karakter.
  final Uint8List? character;

  final List<PosterTrack> tracks;
  final PosterCanvas canvas;

  /// Penyesuaian per kartu (index 0..3).
  final List<PosterAdjust> adjusts;

  /// Urutan tumpuk: false = karakter di depan kartu, true = kartu di depan
  /// karakter.
  final bool cardsOnTop;

  final double darken;

  static final double _groupCenterY = posterPoses.fold<double>(0, (sum, p) => sum + p.fy) /
      posterPoses.length;

  @override
  Widget build(BuildContext context) {
    final k = canvas.k;
    final w = canvas.width.toDouble();
    final h = canvas.height.toDouble();

    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: Image.memory(
                photo,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
            if (darken > 0)
              Positioned.fill(
                child: ColoredBox(color: Colors.black.withValues(alpha: darken)),
              ),
            // Kartu + karakter: Stack menggambar anak terakhir paling atas.
            // Default (cardsOnTop=false) kartu DULU, karakter TERAKHIR —
            // jadi badan orang menimpa kartu, bukan sebaliknya.
            if (character != null && cardsOnTop) _characterLayer(),
            for (var i = 0; i < 4; i++) _card(i, k, w, h),
            if (character != null && !cardsOnTop) _characterLayer(),
          ],
        ),
      ),
    );
  }

  Widget _characterLayer() => Positioned.fill(
        child: Image.memory(
          character!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );

  Widget _card(int i, double k, double w, double h) {
    final pose = posterPoses[i];
    final adj = i < adjusts.length ? adjusts[i] : const PosterAdjust();
    final cw = 420 * k;
    final ch = 700 * k;
    // Grup kartu di acuan 9:16 agak ke atas; di rasio lain (1:1, 4:5, 16:9)
    // digeser sedikit ke tengah biar margin atas/bawah seimbang.
    final shiftY = (0.5 - _groupCenterY) * 0.8;
    final cx = (pose.fx + adj.dx) * w;
    final cy = (pose.fy + shiftY + adj.dy) * h;
    final zoom = (1 + adj.dz).clamp(0.35, 2.2);
    final track = tracks.isEmpty ? PosterTrack(query: '', title: 'Judul', artist: 'Artis') : tracks[i % tracks.length];
    final m = Matrix4.identity()
      ..setEntry(3, 2, 1 / (1700 * k))
      ..rotateY((pose.yaw + adj.rotY) * pi / 180)
      ..rotateX((pose.pitch + adj.rotX) * pi / 180)
      ..rotateZ((pose.roll + adj.rotZ) * pi / 180);

    return Positioned(
      left: cx - cw * zoom / 2,
      top: cy - ch * zoom / 2,
      width: cw * zoom,
      height: ch * zoom,
      child: Transform(
        alignment: Alignment.center,
        transform: m,
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: 420,
            height: 700,
            child: MusicCard(track: track),
          ),
        ),
      ),
    );
  }
}

/// Satu kartu pemutar musik, digambar pada ukuran logis 420x700.
class MusicCard extends StatelessWidget {
  const MusicCard({super.key, required this.track});

  final PosterTrack track;

  static const _body = [Color(0xF242444D), Color(0xF21A1B20)];
  static const _w = 420.0;
  static const _h = 700.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _w,
      height: _h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(46),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _body,
        ),
        border: Border.all(color: Colors.white24, width: 2.5),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 10)),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // cover art
          Positioned(
            left: 30,
            top: 30,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: SizedBox(
                width: 360,
                height: 360,
                child: _CoverArt(track: track),
              ),
            ),
          ),
          // judul
          Positioned(
            left: 30,
            top: 428,
            width: 312,
            child: Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Anton',
                fontSize: 41,
                height: 1.1,
                color: Colors.white,
              ),
            ),
          ),
          // artis
          Positioned(
            left: 30,
            top: 482,
            width: 312,
            child: Text(
              track.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'DMMono',
                fontSize: 24,
                height: 1.1,
                color: Color(0xCCFFFFFF),
              ),
            ),
          ),
          // love
          Positioned(
            right: 34,
            top: 438,
            child: Icon(Icons.favorite_border,
                size: 30, color: Colors.white.withValues(alpha: 0.85)),
          ),
          // progres
          Positioned(
            left: 30,
            top: 552,
            width: 360,
            child: _Progress(track: track),
          ),
          // waktu
          Positioned(
            left: 30,
            top: 568,
            child: Text(
              fmtTime(track.seconds * track.progress),
              style: const TextStyle(
                  fontFamily: 'DMMono',
                  fontSize: 18,
                  color: Color(0x99FFFFFF)),
            ),
          ),
          Positioned(
            right: 30,
            top: 568,
            child: Text(
              '-${fmtTime(track.seconds * (1 - track.progress))}',
              style: const TextStyle(
                  fontFamily: 'DMMono',
                  fontSize: 18,
                  color: Color(0x99FFFFFF)),
            ),
          ),
          // kontrol
          const Positioned(
            left: 0,
            right: 0,
            top: 606,
            child: _Controls(),
          ),
          // volume
          const Positioned(
            left: 30,
            right: 30,
            top: 660,
            child: _Volume(),
          ),
          // kilau pojok
          const Positioned(
            right: -12,
            top: -12,
            child: _Sparkle(size: 54),
          ),
        ],
      ),
    );
  }
}

class _CoverArt extends StatelessWidget {
  const _CoverArt({required this.track});
  final PosterTrack track;

  @override
  Widget build(BuildContext context) {
    final cover = track.cover;
    if (cover != null && cover.isNotEmpty) {
      return Image.memory(cover, fit: BoxFit.cover, gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _GradientCover(track: track));
    }
    return _GradientCover(track: track);
  }
}

class _GradientCover extends StatelessWidget {
  const _GradientCover({required this.track});
  final PosterTrack track;

  @override
  Widget build(BuildContext context) {
    final rnd = Random(track.title.hashCode ^ track.artist.hashCode);
    final h1 = rnd.nextInt(360).toDouble();
    final h2 = (h1 + 40 + rnd.nextInt(120)) % 360;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSLColor.fromAHSL(1, h1, 0.7, 0.48).toColor(),
            HSLColor.fromAHSL(1, h2, 0.75, 0.22).toColor(),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Text(
            track.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Anton',
              fontSize: 44,
              height: 1.05,
              color: Color(0xEBFFFFFF),
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.track});
  final PosterTrack track;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 18,
      child: LayoutBuilder(
        builder: (context, c) {
          final x = c.maxWidth * track.progress;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 6,
                child: Container(height: 5, color: Colors.white.withValues(alpha: 0.25)),
              ),
              Positioned(
                left: 0,
                top: 6,
                child: Container(width: x, height: 5, color: Colors.white.withValues(alpha: 0.92)),
              ),
              Positioned(
                left: x - 8,
                top: 0,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.skip_previous, size: 34, color: Colors.white),
        SizedBox(width: 22),
        Icon(Icons.pause, size: 38, color: Colors.white),
        SizedBox(width: 22),
        Icon(Icons.skip_next, size: 34, color: Colors.white),
      ],
    );
  }
}

class _Volume extends StatelessWidget {
  const _Volume();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.volume_up_outlined, size: 26, color: Colors.white.withValues(alpha: 0.7)),
        const SizedBox(width: 12),
        Expanded(
          child: Stack(
            children: [
              Container(height: 4, color: Colors.white.withValues(alpha: 0.25)),
              FractionallySizedBox(
                widthFactor: 0.55,
                child: Container(height: 4, color: Colors.white.withValues(alpha: 0.8)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Icon(Icons.volume_up, size: 26, color: Colors.white.withValues(alpha: 0.7)),
      ],
    );
  }
}

/// Bintang 4 sudut ala Auralys.
class _Sparkle extends StatelessWidget {
  const _Sparkle({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(size: Size.square(size), painter: _SparklePainter()),
    );
  }
}

class _SparklePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final paint = Paint()
      ..color = Colors.white
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.12);
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + r * 0.08, c.dy - r * 0.08, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + r * 0.08, c.dy + r * 0.08, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - r * 0.08, c.dy + r * 0.08, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - r * 0.08, c.dy - r * 0.08, c.dx, c.dy - r);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
