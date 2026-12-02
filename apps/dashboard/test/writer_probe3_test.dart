import 'dart:io';
import 'package:pdf/src/pdf/font/ttf_parser.dart';
import 'package:pdf/src/pdf/font/ttf_writer.dart';

void main() {
  final raw = File('/tmp/chars_for_dart.txt').readAsStringSync();
  final chars = raw.trim().split(' ').map(int.parse).toList();
  final ttf = TtfParser(File('assets/fonts/Vazirmatn-Regular.ttf')
      .readAsBytesSync()
      .buffer
      .asByteData());
  print('chars: ${chars.length}, ZWNJ at index ${chars.indexOf(0x200C)}');
  // انتظار: GID(k) = گلیف اصلی chars[k]
  final expected = <int, int>{};
  for (var i = 0; i < chars.length; i++) {
    final g = ttf.charToGlyphIndexMap[chars[i]] ?? 0;
    expected[i] = g;
    final d = ttf.readGlyph(g).data.lengthInBytes;
    print('chars[$i]=U+${chars[i].toRadixString(16)} -> orig GID $g len=$d');
  }
  final out = TtfWriter(ttf).withChars(chars);
  final sub = TtfParser(out.buffer.asByteData());
  print('--- subset numGlyphs=${sub.numGlyphs} (expected ${chars.length})');
  var mismatch = 0;
  for (var i = 0; i < chars.length && i < sub.numGlyphs; i++) {
    final g = sub.readGlyph(i);
    final exp = expected[i]!;
    final expLen = ttf.readGlyph(exp).data.lengthInBytes;
    final ok = g.data.lengthInBytes == expLen;
    if (!ok) mismatch++;
    print('sub GID$i len=${g.data.lengthInBytes} expectedOrig=$expLen ${ok ? "OK" : "*** MISMATCH ***"}');
  }
  print('total mismatches: $mismatch');
}
