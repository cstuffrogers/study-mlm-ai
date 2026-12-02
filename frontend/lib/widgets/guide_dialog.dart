// 软件使用说明弹窗 — 首页「引导」按钮点击后弹出。
// 纯 UI，不发网络请求；内容涵盖本系统的主要学习闭环与配置入口。
import 'package:flutter/material.dart';
import '../models/message.dart';
import '../theme/app_theme.dart';

/// 每种模式「什么时候用它」——模式本身（标签 + 会给什么）取自 ChatMode，
/// 保证界面说明与引擎真实产物一致，不在两处各写一遍。
const List<String> _whenUse = [
  '在对话框里直接打字提问，或选中一句原文带着它问，不套模式架子',
  '读一段看不懂的原文，先要一个准确的界定和依据',
  '想自己动脑：只要递进的问题，不要现成答案',
  '准备跟人辩论，或要应付别人对这句话的质疑',
  '写文章要找跨著作印证，或把概念和别的书串起来',
];

/// 弹出《软件使用说明》。可在任意有 BuildContext 的页面调用。
Future<void> showUsageGuide(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.hero)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(gradient: AppColors.heroGradient),
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 16),
              child: Row(children: [
                const Icon(Icons.auto_stories_rounded, color: Colors.white, size: 24),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('软件使用说明',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _GuideSection(
                      icon: Icons.play_circle_outline,
                      title: '一、开始学习',
                      lines: [
                        '1. 首页先选「学习路线」，再点选「起始章节」。',
                        '2. 底部「深入学习」进入章节导读；有原文时也可点「查看原文」直接读本机正文库。',
                        '3. 学完导读后可点「学完导读，开始章节测试」检验掌握度。',
                        '4. 想问点什么：直接打开会话输入框打字（默认就是「对话」）；想就某一句问，先在正文里选中它，再点浮出的小面板——对话 / 释义 / 追问 / 辩难 / 关联，选哪种都行。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.record_voice_over_outlined,
                      title: '二、深入学习页',
                      lines: [
                        '· 红色顶部卡最左侧的小喇叭：一次性朗读整页导读（背景/概念/正文/要点/思考题/知识点/延伸阅读）。再点一次停止。',
                        '· 右上角书本图标「查看原文」：进入该章著作的分页原文阅读器。'
                            '一部著作被路线上几章共用时（如《大众哲学》），点开先给两个选项——「读本章原文」只读本章那几章（读《大众哲学》建坐标系那一章就是第一～二章，86 段），'
                            '「读整本原文」才是全书。',
                        '·「相关原文」按钮：点开对应原文卡片，可核对著作、位置与正文；界面不再显示内部编码。',
                        '· 「该读哪部分原文」：定位到正文导读段落，并按板块跳到相关原文。',
                        '· 右上角「相关原文」卡片里可拖动选中正文，选中即浮出「对话 / 释义 / 追问 / 辩难 / 关联」小面板；关掉卡片时正在朗读的内容会自动停止。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.touch_app_outlined,
                      title: '三、选中文字 → AI 问答',
                      lines: [
                        '· 在导读、原文、原文卡片、溯源卡片里拖动选中一段文字，都只浮出本应用的「对话 / 释义 / 追问 / 辩难 / 关联」小面板，不弹系统自带的「复制 / 全选」菜单，两套浮框不会同时出现。',
                        '· 需要复制时点小面板里的「复制」即可。',
                        '· 小面板里的小喇叭可以朗读选中的那段话；把面板收起（点「关闭」/ 发问 / 选中别处 / 退出原文卡片）时，朗读会立即停止。',
                        '· 点「对话」以外的模式（释义 / 追问 / 辩难 / 关联）会立刻把选中文字作为锚点发问：这几枚是「就这段怎么展开」的一次性指令。模式只对那一条生效，之后在浮窗里打字提问就是「对话」（不再沿用上一个模式）。浮窗可拖动、收起、通过底部 AI 按钮重开。',
                        '· 点「对话」不会替你把问题问出去：选中的原句会挂到输入框上方（提示「已带入你选的原句」），等你打完自己的问题，再连同这句原文一起发给 AI；不想带就点那条提示上的 ×。',
                        '· 生成中会显示等待状态，失败会显示错误与「重试」。',
                        '· AI 回答不显示任何内部编号；需要核对依据时，点回答下方的「相关原文」按钮即可跳到原著对应位置对照阅读。',
                      ],
                    ),
                    _GuideSection(
                      icon: Icons.fork_right_rounded,
                      title: '四、五种对话方式各给什么　【重点】',
                      lines: <String>[
                        '入口：① 对话——直接往对话框里打字，或选中一段文字后在小面板里点「对话」（原句先挂起，你打完问题再一起发，不会替你发问）；② 释义 / 追问 / 辩难 / 关联——先选中一段文字，再点浮出的小面板里对应模式，点一下即发。',
                        '对话框里不能切换模式：进去之后就是「对话」，输入框左右没有任何模式按钮。要换方式必须回到原文里重新选中、点小面板上的模式。',
                        '每条回答上方都用文字标出用的是哪种方式（不只靠颜色区分），回答里的引文都带出处。',
                        for (final m in ChatMode.values) '· ${m.label}：${m.desc}',
                        '什么时候用哪个：',
                        for (var i = 0; i < ChatMode.values.length && i < _whenUse.length; i++)
                          '　　${ChatMode.values[i].label} —— ${_whenUse[i]}',
                        '只有「追问」会把问题抛回给你；其余模式把话说完整就停，不在结尾追加提问。',
                        '同一句原文换模式会拿到完全不同的产物：模式不是换皮，是换产物。拿不准就先看「释义」，它先给逐字引文和出处，再给界定。',
                        '本机引擎（没配大模型）也照这套产出；配了在线模型则由模型作答，但同样要过立场层。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.swap_horiz_rounded,
                      title: '五、对话浮窗里的「批判性阅读」按钮　【重点】',
                      lines: [
                        '· 位置：AI 对话浮窗顶部标题栏右侧的双向箭头 ⇄ 按钮（红色高亮为「开」，白色为「关」）。',
                        '· 用法：默认关闭；点一下开启后，再发送的问题才会按批判性阅读模式回答，已生成的回答不会变化。开关状态会保留（收起浮窗再打开、切换章节仍在），直到你再点一次关掉或重启应用。',
                        '· 作用：仅当需要涉及西方马克思主义、修正主义等非正统概念时才生效。系统不是把它们当作「另一种视角」中立介绍，而是以「指出其错误」的批判姿态呈现，并用【批判对象·非借鉴】…【/批判对象】标记包住，说明错在哪、与正统原理如何对立；标记外仍只用正统原理解释。',
                        '· 与「辩难」模式的区别：辩难模式是让你练习批判历史上的唯心主义/机械唯物主义；本按钮用于阅读非正统文本时的概念防火墙，二者互不等价。',
                        '· 若回答触发「防偏离拦截」，拦截卡片会提示可切换此模式；开启后点「重试」重新提问即可。不需要时再点一次按钮关掉。',
                      ],
                    ),
                    _GuideSection(
                      icon: Icons.tune_outlined,
                      title: '六、功能中心与大模型 API',
                      lines: [
                        '· 首页就是「选学习路线」：三张路线卡片，点一张进入该路线的章节地图。',
                        '· 首页右上四个图标：功能中心（学习路线 / 学习分析 / 原著浏览 / 对话历史 / 错题本 / LLM 大模型 API 配置 / 本机数据 / 关于）、LLM 大模型 API 配置、学习分析、本使用说明。',
                        '· 「关于」里可查看客户端版本、内容数据版本、项目地址与作者；地址与署名是代码内置的固定值，客户端不提供修改入口（改了不生效，需重新构建）。',
                        '· 「LLM 大模型 API 配置」里填写 API Key / Base URL / 模型名即可启用在线大模型（OpenAI 兼容端点）；可先点「测试连接」。',
                        '· 密钥只存在本机、不上传；保存后下一次提问即生效。不填密钥、断网或调用失败时自动回退本机引擎，回答上方会标出「本机引擎」还是「在线模型」。',
                        '· 推理型模型建议保持「关闭思维链」开启，并把对话超时设为 30 秒以上，否则可能因响应过慢回退本机引擎。',
                        '· 无论哪种引擎，回答都要过本机立场层：偏离表述会被拦下，开启「批判性阅读」后才作为被批判对象呈现。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.chrome_reader_mode_outlined,
                      title: '七、原文阅读器（分页读原著）',
                      lines: [
                        '· 进入方式：章节页右上角书本图标「查看原文」，或任意「相关原文」按钮跳到对应位置。',
                        '· 右上角书本图标 = 「查看原文」（有范围的章节打开的是本章那几章，标题栏会写「本章原文 · 范围」）；右上角对话图标 = 打开会话浮窗。对话图标只打开空会话，不会自动替你发问，问什么由你自己说。',
                        '· 右上角小喇叭 = 朗读当前这一页。',
                        '· 右上角耳机图标 = 自动连续发声，弹三个选项：当前页循环播放 / 从当前页播到结束 / 播完再整篇循环。选完自动往下念，念完一页自动翻到下一页；切后台、息屏也继续念，退出原文页才停。连续朗读时底部栏会显示「连续朗读 · 模式」和「停止」。连续朗读时状态条前面还有一个暂停/播放按钮：点暂停只停声音、进度和音频缓冲都保留，再点一下从暂停处接着念（不会从头来回）。连续朗读中手动翻页 = 把朗读跟到新的一页，不会停。改字号会重新分页，连续朗读会先停下。',
                        '· 翻页即停朗读：未开自动连续发声时，上一页/下一页、左右滑动、跳页、页码输入框跳转，都会先停掉正在朗读的内容，避免听到的和你看到的对不上。同一页里滚动、改字号不会打断朗读。',
                        '· 退出阅读器、切到别的页面、切到后台或息屏，朗读都会停（自动连续发声按你的要求在后台继续，直到退出原文页）。',
                        '· 会话浮窗里每条回答都有小喇叭；收起浮窗时，正在朗读的那条会自动停止。',
                      ],
                    ),
                    _GuideSection(
                      icon: Icons.menu_book_outlined,
                      title: '八、关于原文',
                      lines: [
                        '· 标「有原文」的章节，正文随安装包内置（构建期由 sources/texts 导出），阅读器中的文字均为原文照录。',
                        '· 内容库里没有逐条标注的导读型知识点，只提供「相关原文」入口，其中片段为关键词检索所得、非逐条权威溯源，绝不冒充权威溯源。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.delete_outline_rounded,
                      title: '九、错题本　【重点】',
                      lines: [
                        '错题本只收录答错的题：从「功能中心 → 错题本」进入，默认只看错题。点开任一条记录即可展开查看完整题面、你的答案、正确答案、解析、错因与作答时间，长题面不再被截断。',
                        '展开区底部左侧是「溯源 原文分片」按钮（可跳转对应原文片段），右侧是「删除」按钮，两者同行平行排列。点删除会先问「是否已掌握这道题」：未掌握选「未掌握，先保留」，记录留在错题本继续复习；已掌握选「已掌握，删除」，该条记录从错题本移除。',
                        '删除只删掉这一条作答记录，不会回退或抹掉已经累积的掌握度——掌握度是多次学习行为累积的信号，删掉一次作答不影响整体分数；想刷新掌握度，重新作答即可。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.emoji_events_outlined,
                      title: '十、知识点掌握度　【重点】',
                      lines: [
                        '每个章节对应若干知识点。掌握度用五个等级衡量，分数由已产生的学习行为实时计算。',
                        '· 章节测试的出题口径：题库按**知识点**归集，每个知识点通常有 2～4 道不同问法；每次测验**每个知识点只出一道题**（题量等于本章知识点数，最多 12 道），组内优先出客观题、并避开你最近两次做过的题。费曼自述题每卷必出，知识点较多（≥ 6）时卷末再加一道应用题——主观题就这两道，不会因为知识点多而线性变多。',
                        '· 费曼自述、应用题等主观题按「术语正统性 / 逻辑自洽 / 概念层次」三维度评分；作答过于简短（不足十个字）会被视为未实质作答、得分很低，请给出完整论述。',
                        '· 未接触（unseen）：分数低于 0.2，尚未做任何评估性学习。',
                        '· 初学（beginner）：0.2 ~ 0.45，开始做题或复习，初步接触。',
                        '· 熟悉（familiar）：0.45 ~ 0.7，经过练习，基本掌握但不够扎实。',
                        '· 精通（proficient）：0.7 ~ 0.85，答题正确率较高、理解稳定。',
                        '· 贯通（mastered）：分数达到 0.85 以上，且费曼自述通过（≥0.8），才算真正贯通。',
                        '分数 = 各分项加权求和后除以已存在分项的权重和（缺项不拉低分数，只统计已有数据）。分项权重：答题正确率 0.60、难度适应 0.15、稳定性 0.10、对话学习 0.10、费曼自述 0.05。',
                        '只有评估性学习行为才会写入掌握度：做章节测试、复习回顾、对话学习、费曼自述。单纯阅读原文或看导读不写掌握度，分数不会变化。',
                        '掌握度可在「学习分析」页查看分布，也可在路线地图的章节条目上看到每个章节的掌握分数。',
                        '· 路线地图顶部的「该复习了 · 抗遗忘」卡片分两张清单：“到期复习”是保持率降到 0.9 以下的知识点，点「还记得 / 忘了」完成一次自评，卡片会当场告诉你下次什么时候再来；“建议巩固”是已经掌握、但还没到期的那几个，只给「去做巩固题」——直接进该章章节测试，不需要自评（没被提问就不好说记不记得）。两种条目的复习间隔算法相同，到期前不会打扰你。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.emoji_events_outlined,
                      title: '十一、学习勋章',
                      lines: [
                        '学习勋章记录你在各维度的学习成就，共 29 枚，分知识掌握、贯通、里程碑、答题、路线、连续学习、对话七类。',
                        '每枚勋章都配有独一无二的动感图标：已获得的勋章金色发光、四角星点错相闪烁，未获得的以灰色质感展示并标注获取条件与当前进度，一眼可辨。',
                        '点开勋章卡片可查看达成条件与进度；达成新勋章时会弹出金色开箱动画。',
                      ],
                    ),
                    const _GuideSection(
                      icon: Icons.shield_outlined,
                      title: '十二、升级与数据保留　【重点】',
                      lines: [
                        '· 更新说明：「功能中心 → 关于」页有一张「更新说明」卡片，写着本版改了什么；点「历史版本」可以看之前几版的说明。升级并第一次打开新版本时，会自动弹一次「本次更新内容」，看过后不再重复弹出（跨了好几个版本升级时，中间几版的变化会一并列出）。',
                        '· 安卓版支持应用内更新：只在第一次打开应用时自动查一次新版（从后台切回来不会反复弹），有更新会弹「发现新版本」，点「下载更新」就在后台下载，下载期间可以照常用应用；下完再单独问一句「现在装吗」。也可以随时到「功能中心 → 关于 → 检查更新」手动查，同样走后台下载（关于页能看到进度条）；查不到会明确提示「已是最新版本」。',
                        '· 首次点「立即安装」时，系统可能弹「是否允许安装未知应用」——这是安卓系统对「从应用内装包」的统一要求，不是本应用在索取额外权限。',
                        '· 更新框里有「稍后」和「去网页下载」两个退路；下载进度是真实的，文件不完整不会拿去安装；装不装最后都由你点，不会静默安装。',
                        '· 自动更新只在安卓版提供；桌面版与网页版请在「关于 → 去下载页」下载。',
                        '· 内置内容数据（题库、原著正文、学习路线、章节导读等）在构建期打包进安装包，随版本更新一并替换：装新版本即拿到该版本的最新内容数据，旧版本的内容数据不会残留。内容数据版本可在「关于」页查看；客户端版本与内容数据版本是两套编号，不必对齐。',
                        '· 覆盖安装新版本不会清空本机数据。对话记录、学习记录（答题流水与测验）、学情（掌握度与校准）、章节进度、原文笔记/书签/划线、原文阅读进度、大模型 API 设置全部原样保留——前提是安装官方包（包名与签名一致）。',
                        '· 会丢数据的只有三种情况：卸载重装、换手机、在系统设置里「清除应用数据」。这三种请先到「功能中心 → 本机数据」，点「导出到文件」把备份 JSON 存到应用文档目录；换机时把该文件传到新手机，再点「从文件恢复」灌回。备份只做文件导入导出，不再提供复制/粘贴。',
                        '· 恢复是合并式的：同名记录以备份为准，本机有而备份里没有的数据不会被删除。API Key 出于安全默认不进备份；确实需要换机免重填时，可在「我的数据」页勾选「备份里包含 API Key」再导出（那份文件是明文，注意保管）。',
                        '· 所有数据只存本机（不注册、不上传），卸载应用即一并删除，请自行留底。',
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.brand,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('我知道了', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _GuideSection extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<String> lines;
  const _GuideSection({required this.icon, required this.title, required this.lines});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 17, color: AppColors.brand),
            const SizedBox(width: 7),
            // 标题可能很长（如「五、对话浮窗里的「批判性阅读」按钮　【重点】」），
            // 窄屏 + 字号放大时必须换行，否则整行向右溢出。
            Expanded(
              child: Text(title, style: const TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink700)),
            ),
          ]),
          const SizedBox(height: 6),
          ...lines.map((l) => Padding(
                padding: const EdgeInsets.only(left: 24, bottom: 4),
                child: Text(l, style: const TextStyle(
                    fontSize: 12.5, height: 1.65, color: AppColors.ink500)),
              )),
        ],
      ),
    );
  }
}
