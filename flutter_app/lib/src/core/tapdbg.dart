// TEMP 诊断：卡片轻点丢失排查用，合并前删除。
import 'dart:io';

import 'package:flutter/foundation.dart';

final Stopwatch _clock = Stopwatch()..start();
final File? _file = _open();

File? _open() {
  try {
    return File('${Directory.systemTemp.path}/tapdbg.log');
  } catch (_) {
    return null;
  }
}

void tapdbg(String msg) {
  final line = '[tapdbg] +${_clock.elapsedMilliseconds} $msg';
  debugPrint(line);
  try {
    _file?.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  } catch (_) {}
}
