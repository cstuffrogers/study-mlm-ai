// 把 Float32 采样写成标准 WAV（PCM16 单声道）——纯 Dart、无 dart:io 之外的依赖，
// 便于单测（UnitTest 里直接把 samples 写进临时文件再读回头校验采样率/时长）。
//
// 为什么不用 sherpa 自带的 writeWave：
//   · 它走 FFI 落盘，只能在加载了原生库的进程里跑，测试里起不了；
//   · 我们需要「durMs」来兜底播放超时，自己写能顺手算准。
import 'dart:io';
import 'dart:typed_data';

/// 写 WAV 文件；返回时长（毫秒）。
int writeWavPcm16(File file, Float32List samples, int sampleRate) {
  final bytes = encodeWavPcm16(samples, sampleRate);
  file.writeAsBytesSync(bytes, flush: true);
  if (sampleRate <= 0) return 0;
  return (samples.length * 1000 / sampleRate).round();
}

/// 生成 WAV 字节（44 字节头 + PCM16 数据）。
Uint8List encodeWavPcm16(Float32List samples, int sampleRate) {
  final dataLen = samples.length * 2;
  final out = Uint8List(44 + dataLen);
  final view = ByteData.view(out.buffer);

  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      out[offset + i] = s.codeUnitAt(i);
    }
  }

  ascii(0, 'RIFF');
  view.setUint32(4, 36 + dataLen, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  view.setUint32(16, 16, Endian.little); // fmt chunk 大小
  view.setUint16(20, 1, Endian.little); // PCM
  view.setUint16(22, 1, Endian.little); // 单声道
  view.setUint32(24, sampleRate, Endian.little);
  view.setUint32(28, sampleRate * 2, Endian.little); // byteRate
  view.setUint16(32, 2, Endian.little); // blockAlign
  view.setUint16(34, 16, Endian.little); // bitsPerSample
  ascii(36, 'data');
  view.setUint32(40, dataLen, Endian.little);

  var o = 44;
  for (var i = 0; i < samples.length; i++) {
    var v = samples[i];
    if (v.isNaN) v = 0;
    if (v > 1.0) v = 1.0;
    if (v < -1.0) v = -1.0;
    final s = (v * 32767.0).round();
    view.setInt16(o, s, Endian.little);
    o += 2;
  }
  return out;
}
