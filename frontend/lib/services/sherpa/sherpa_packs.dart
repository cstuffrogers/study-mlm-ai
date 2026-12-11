// 本地语音包（离线神经网络合成）的**型号清单**——纯 Dart，不碰 dart:io，
// 所以 Web 端也能编译（Web 只展示说明，不提供下载，见 sherpa_backend_stub.dart）。
//
// 为什么要有这一层：
//   1) 安卓系统 TTS 能不能出声取决于手机里装没装引擎（很多国产 ROM 出厂不带），
//      装没装我们控制不了；离线包是 App 自己带进来的模型，装上就一定读得出来。
//   2) 页面上要如实写清「几个音色 / 多大 / 多少采样率 / 有什么代价」，
//      不能让用户下完 124MB 才发现只有一类音色。数字全部来自模型文件实测
//      （HEAD Content-Length），不是估算。
//
// 口径（不要夸大）：
//   · 音色数量 = 模型里的 speaker 数量（sid 取值范围 0..speakers-1），
//     多说话人模型的训练数据往往是「网络抓来的杂锦」，**能听的只有少数编号**，
//     页面必须照实说，不许写成「803 种好听的音色」。
//   · 采样率是模型原生输出，不做重采样；16k 就是 16k 的音质。
//   · 这 4 个模型都由社区（csukuangfj / HF）转换发布，仓库里没有附商用授权；
//     App 内定位为「个人学习试听」，页面上要写清楚，不承诺可商用。

/// 一个模型文件条目（下载时按这个清单逐个抓，字节数用于算进度与校验）。
class SherpaPackFile {
  const SherpaPackFile(this.name, this.bytes);

  /// 仓库里的文件名，落地后仍用这个名字（引擎按名字找 lexicon/tokens）。
  final String name;

  /// 实测字节数（Content-Length）。下载完要核对，防止拿到半个文件。
  final int bytes;
}

/// 一个可选装的本地语音包。
class SherpaPack {
  const SherpaPack({
    required this.id,
    required this.name,
    required this.tagline,
    required this.cost,
    required this.speakers,
    required this.sampleRate,
    required this.repo,
    required this.modelFile,
    required this.files,
    this.lexicon = 'lexicon.txt',
    this.tokens = 'tokens.txt',
  });

  /// 稳定 id（存盘目录名 + 设置里记的值，别改）。
  final String id;

  /// 给用户看的名字。
  final String name;

  /// 一句话特点（「是什么」）。
  final String tagline;

  /// 一句话代价（「要忍什么」），必须和 tagline 一样显眼。
  final String cost;

  /// 模型里的说话人（音色）数量；sid 范围 0..speakers-1。
  final int speakers;

  /// 原生采样率（Hz）。
  final int sampleRate;

  /// HuggingFace 仓库（mirror 只换域名）。
  final String repo;

  /// 主模型文件名（onnx）。
  final String modelFile;

  /// 需要下载的全部文件（含主模型）。
  final List<SherpaPackFile> files;

  /// 词典文件名（VITS 中文必填）。
  final String lexicon;

  /// tokens 文件名。
  final String tokens;

  /// 总体积（字节）。
  int get bytes => files.fold<int>(0, (a, f) => a + f.bytes);

  /// 展示用体积：整 MB。
  int get sizeMb => (bytes / (1024 * 1024)).round();

  /// 展示用体积文案。
  String get sizeLabel => '约 $sizeMb MB';

  /// 展示用采样率文案（照模型原生值写：44.1 / 16 / 22.05 kHz，不四舍五入成 22.1）。
  String get rateLabel {
    final khz = sampleRate / 1000;
    final s = khz == khz.roundToDouble()
        ? khz.round().toString()
        : (khz * 10 == (khz * 10).roundToDouble()
            ? khz.toStringAsFixed(1)
            : khz.toStringAsFixed(2));
    return '$s kHz';
  }

  /// 展示用音色数文案。
  String get speakersLabel => speakers <= 1 ? '1 个音色' : '$speakers 个音色';
}

/// 全部可选型号。顺序 = 页面展示顺序：先「体积小、一定能用」的，再多的。
class SherpaPacks {
  SherpaPacks._();

  /// 应用里统一显示的授权口径（4 个型号都适用）。
  static const String licenseNote = '模型由社区（csukuangfj / HuggingFace）转换发布，仓库未附商用授权；'
      '本 App 内仅用于个人学习试听，商用请自行确认授权。';

  static const SherpaPack melo = SherpaPack(
    id: 'melo_zh_en',
    name: 'MeloTTS 中英双语',
    tagline: '中英混读不跳字，44.1 kHz，4 个型号里音质最好',
    cost: '只有 1 个音色；int8 量化版（体积减半、细节略欠）；体积仍有 60 MB',
    speakers: 1,
    sampleRate: 44100,
    repo: 'csukuangfj/vits-melo-tts-zh_en',
    modelFile: 'model.int8.onnx',
    files: <SherpaPackFile>[
      SherpaPackFile('model.int8.onnx', 53517430),
      SherpaPackFile('tokens.txt', 655),
      SherpaPackFile('lexicon.txt', 6837671),
      SherpaPackFile('date.fst', 59154),
      SherpaPackFile('number.fst', 64482),
    ],
  );

  static const SherpaPack fanchenC = SherpaPack(
    id: 'fanchen_c',
    name: '梵晨 C 多音色',
    tagline: '187 个中文说话人，从温柔女声到播音男声都有机会挑到',
    cost: '16 kHz，底噪与口音参差；187 个编号里顺耳的只占一部分，需要逐个试听',
    speakers: 187,
    sampleRate: 16000,
    repo: 'csukuangfj/vits-zh-hf-fanchen-C',
    modelFile: 'vits-zh-hf-fanchen-C.onnx',
    files: <SherpaPackFile>[
      SherpaPackFile('vits-zh-hf-fanchen-C.onnx', 121266652),
      SherpaPackFile('tokens.txt', 331),
      SherpaPackFile('lexicon.txt', 2457843),
      SherpaPackFile('date.fst', 59154),
      SherpaPackFile('number.fst', 64482),
    ],
  );

  static const SherpaPack theresa = SherpaPack(
    id: 'theresa',
    name: 'Theresa（二次元角色声线）',
    tagline: '804 个说话人，22.05 kHz，音色偏年轻',
    cost: '804 个编号来自混杂的游戏语音数据，大多数不稳定或带杂音，能用的只有少数；'
        '音色风格偏二次元，不适合严肃长文',
    speakers: 804,
    sampleRate: 22050,
    repo: 'csukuangfj/vits-zh-hf-theresa',
    modelFile: 'theresa.onnx',
    files: <SherpaPackFile>[
      SherpaPackFile('theresa.onnx', 121913906),
      SherpaPackFile('tokens.txt', 268),
      SherpaPackFile('lexicon.txt', 2764076),
      SherpaPackFile('date.fst', 59154),
      SherpaPackFile('number.fst', 64482),
    ],
  );

  static const SherpaPack eula = SherpaPack(
    id: 'eula',
    name: 'Eula（二次元角色声线）',
    tagline: '804 个说话人，22.05 kHz，偏清亮的声线多一些',
    cost: '同 Theresa：编号多但可靠的不多，需要逐个试听；二次元音色，长文精读容易出戏',
    speakers: 804,
    sampleRate: 22050,
    repo: 'csukuangfj/vits-zh-hf-eula',
    modelFile: 'eula.onnx',
    files: <SherpaPackFile>[
      SherpaPackFile('eula.onnx', 121913906),
      SherpaPackFile('tokens.txt', 268),
      SherpaPackFile('lexicon.txt', 2764076),
      SherpaPackFile('date.fst', 59154),
      SherpaPackFile('number.fst', 64482),
    ],
  );

  static const List<SherpaPack> all = <SherpaPack>[melo, fanchenC, theresa, eula];

  static SherpaPack? byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }
}
