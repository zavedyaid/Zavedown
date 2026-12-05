import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zavedown/services/promo.dart';
import 'package:zavedown/widgets/promo_carousel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PromoSlide.fromJson', () {
    test('membaca slide yang valid', () {
      final s = PromoSlide.fromJson({
        'id': 'api',
        'tag': 'api',
        'title': 'ZAVEDYA API',
        'body': 'Downloader lewat API',
        'cta': 'Coba',
        'url': 'https://api.zavedya.id',
        'color': '#2F6BFF',
        'icon': 'code',
      });
      expect(s, isNotNull);
      expect(s!.tag, 'API'); // tag selalu kapital
      expect(s.color, '#2F6BFF');
    });

    test('menolak slide tanpa id/judul/url, url non-http, nonaktif, kedaluwarsa', () {
      expect(PromoSlide.fromJson({'title': 'X', 'url': 'https://a.b'}), isNull);
      expect(PromoSlide.fromJson({'id': 'a', 'url': 'https://a.b'}), isNull);
      expect(PromoSlide.fromJson({'id': 'a', 'title': 'X'}), isNull);
      expect(
        PromoSlide.fromJson(
            {'id': 'a', 'title': 'X', 'url': 'javascript:alert(1)'}),
        isNull,
      );
      expect(
        PromoSlide.fromJson(
            {'id': 'a', 'title': 'X', 'url': 'https://a.b', 'active': false}),
        isNull,
      );
      expect(
        PromoSlide.fromJson({
          'id': 'a',
          'title': 'X',
          'url': 'https://a.b',
          'until': '2020-01-01T00:00:00Z',
        }),
        isNull,
      );
      expect(PromoSlide.fromJson('bukan map'), isNull);
    });
  });

  group('PromoFeed', () {
    test('iklan yang ditutup hilang, iklan baru tetap muncul', () async {
      final cached = [
        {
          'id': 'lama',
          'title': 'LAMA',
          'url': 'https://zavedown.zavedya.id',
        },
        {
          'id': 'baru',
          'title': 'BARU',
          'url': 'https://api.zavedya.id',
        },
      ];
      SharedPreferences.setMockInitialValues({
        'promo_cache': jsonEncode(cached),
        // Cache baru saja diambil: load() tidak mencoba jaringan di tes.
        'promo_cache_at': DateTime.now().millisecondsSinceEpoch,
      });
      final prefs = await SharedPreferences.getInstance();

      var slides = await PromoFeed.load(prefs);
      expect(slides.map((s) => s.id), ['lama', 'baru']);

      await PromoFeed.dismiss(prefs, 'lama');
      slides = await PromoFeed.load(prefs);
      expect(slides.map((s) => s.id), ['baru']);

      await PromoFeed.restoreAll(prefs);
      slides = await PromoFeed.load(prefs);
      expect(slides.map((s) => s.id), ['lama', 'baru']);
    });

    test('penutupan lebih dari 30 hari tidak berlaku lagi', () async {
      final old = DateTime.now()
          .subtract(const Duration(days: 40))
          .millisecondsSinceEpoch;
      SharedPreferences.setMockInitialValues({
        'promo_cache': jsonEncode([
          {'id': 'a', 'title': 'A', 'url': 'https://a.b'},
        ]),
        'promo_cache_at': DateTime.now().millisecondsSinceEpoch,
        'promo_dismissed': jsonEncode({'a': old}),
      });
      final prefs = await SharedPreferences.getInstance();
      final slides = await PromoFeed.load(prefs);
      expect(slides.map((s) => s.id), ['a']);
    });

    test('cache kosong jatuh ke daftar cadangan bawaan', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      // Tanpa jaringan di tes, _fetch gagal dan fallback yang dipakai.
      final slides = await PromoFeed.load(prefs);
      expect(slides, isNotEmpty);
      expect(slides.first.id, PromoSlide.fallback.first.id);
    });
  });

  group('PromoCarousel', () {
    testWidgets('tampil tanpa overflow di layar sempit, bisa ditutup',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final slides = PromoSlide.fallback;
      String? dismissed;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: PromoCarousel(
              slides: slides,
              onOpen: (_) {},
              onDismiss: (s) => dismissed = s.id,
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('IKLAN'), findsOneWidget);
      expect(tester.takeException(), isNull); // tidak ada RenderFlex overflow

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pump();
      expect(dismissed, slides.first.id);

      // Lepas widget supaya Timer auto-geser ikut dibatalkan.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
    });
  });
}
