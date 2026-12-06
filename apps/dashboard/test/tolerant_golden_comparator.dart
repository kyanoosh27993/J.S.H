/// ارزیابی E-1 — کامپاراتور طلایی با تلورانس پیکسلی کوچک
///
/// صفحه‌هایی مثل کارتابل «X دقیقه پیش» نسبی نمایش می‌دهند؛ بین دو اجرا
/// این متن‌ها عوض می‌شوند و عرض ستون‌ها چند پیکسل جابجا — مقایسه سخت‌گیرانه
/// پیکسل‌به‌پیکسل همیشه قرمز می‌شود. این کامپاراتور اجازه‌ی درصد کوچکی از
/// پیکسل‌های متفاوت را می‌دهد تا اسکرین‌شات‌های مرجع پایدار بمانند (شکست‌های
/// واقعیِ رنگ/چیدمان همچنان قرمز می‌شوند).
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

class TolerantLocalFileComparator extends LocalFileComparator {
  /// حداکثر نسبت پیکسل‌های متفاوت مجاز (۰ تا ۱)
  final double maxDiffRate;

  /// حداکثر اختلاف هر کانال رنگی برای «مختلف» حساب شدن یک پیکسل
  final int channelTolerance;

  TolerantLocalFileComparator(
    super.uri, {
    this.maxDiffRate = 0.02,
    this.channelTolerance = 10,
  });

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    // LocalFileComparator.compare هنگام اختلاف استثنا پرتاب می‌کند؛ پس مستقیم
    // با compareLists (بدون استثنا) و بعد تلورانس مقایسه می‌کنیم
    final goldenFile = File.fromUri(basedir.resolve(golden.toString()));
    if (!goldenFile.existsSync()) return false;
    if (autoUpdateGoldenFiles) return true;
    final goldenBytes = await goldenFile.readAsBytes();
    final base =
        await GoldenFileComparator.compareLists(imageBytes, goldenBytes);
    if (base.passed) return true;
    final rate = await diffRate(imageBytes, golden);
    if (rate <= maxDiffRate) {
      print('golden تلورانس: $golden با اختلاف ${(rate * 100).toStringAsFixed(2)}٪ پذیرفته شد');
      return true;
    }
    return false;
  }

  Future<double> diffRate(Uint8List imageBytes, Uri golden) async {
    // مسیر نسبی طلایی نسبت به basedir (نه CWD) حل شود — هماهنگ با super.compare
    final goldenFile = File.fromUri(basedir.resolve(golden.toString()));
    if (!goldenFile.existsSync()) return 1.0;
    final goldenBytes = await goldenFile.readAsBytes();

    final a = await _decode(imageBytes);
    final b = await _decode(goldenBytes);
    if (a.width != b.width || a.height != b.height) return 1.0;

    final ab = (await a.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer.asUint8List();
    final bb = (await b.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer.asUint8List();

    var diff = 0;
    final total = a.width * a.height;
    for (var i = 0; i < total * 4; i += 4) {
      final d = math.max(
          math.max((ab[i] - bb[i]).abs(), (ab[i + 1] - bb[i + 1]).abs()),
          math.max((ab[i + 2] - bb[i + 2]).abs(), (ab[i + 3] - bb[i + 3]).abs()));
      if (d > channelTolerance) diff++;
    }
    a.dispose();
    b.dispose();
    return diff / total;
  }

  Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }
}
