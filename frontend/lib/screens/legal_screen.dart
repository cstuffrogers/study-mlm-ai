// 「法律与隐私」页：隐私政策 + 用户协议 + 免责声明 + 内容来源与版权说明。
//
// 为什么要有这一页（合规必需）：
// · 应用商店审核把「可打开的隐私政策」当硬性项，缺了一律退回；
// · 本应用几乎不收集个人信息，但「不收集」也需要如实说明清楚，不能什么都不写；
// · 内容库含 229 部原著，需要如实交代来源与仍在保护期内的部分，不做模糊表述。
//
// 口径纪律（与本项目其他「如实展示」页面一致）：
// · **不编造**运营者名称、邮箱、备案号。有就如实展示；没有就不展示这几行，
//   **不在用户可见页面写「未配置」待办**（那是开发方的事，不是使用者需要的信息）。
//   需要补齐时改 lib/config/app_meta.dart，见 CONTENT-NOTICE.md。
// · 版权到期日按《著作权法》一般作品口径（作者终生 + 死后 50 年，截止于第 50 年
//   12 月 31 日）如实计算并写明；**具体法律结论请咨询专业人士**，页面不代替法律意见。
import 'package:flutter/material.dart';

import '../config/app_meta.dart';
import '../theme/app_theme.dart';
import '../widgets/rich_bold.dart';

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    // 保护期会自然到期：2027-01-01 起这批作品进入公有领域，文案必须自己跟着变，
    // 否则包装出去的那一版会一直说「现在还受保护」。
    final pending = AppMeta.copyrightPendingCountAt(DateTime.now());
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('法律与隐私')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          _card('一、免责声明', [
            _p('本应用是**个人学习用途的非官方项目**，与人民出版社、中央编译局、'
                '各级党校及任何政党、政府机构均无隶属、授权或合作关系。'),
            _p('应用内全部内容仅用于马克思主义经典著作的阅读与学习研究，'
                '不构成政治宣传、学术定论或任何形式的权威解释。'),
            _p('应用内所有导读、注释、测验题与 AI 回答均为项目自撰的辅助材料，'
                '**不是原著，也不代表官方观点**；引用与理解请以正式出版物为准。'),
            _p('使用者应自行判断内容的适用性。因使用本应用产生的任何后果，'
                '由使用者自行承担。'),
          ]),
          _card('二、隐私政策', [
            _h('我们收集什么'),
            _p('**不收集任何个人信息**。本应用没有账号体系、没有注册登录、'
                '没有埋点统计、没有广告 SDK、没有崩溃上报 SDK，也不向任何服务器'
                '回传使用行为。只有你主动使用可选云端分析时，才会在本机生成随机'
                '匿名设备号并向你配置的云端服务换取匿名令牌，用于区分数据归属；'
                '它不含姓名、邮箱、手机号，也不进备份。'),
            _h('哪些数据存在你的设备上'),
            _bullet('学习记录：章节进度、掌握度、答题记录、错题本、对话历史'),
            _bullet('偏好设置：字号、主题、朗读音色等'),
            _bullet('LLM 大模型配置：你自行填写的 API Key、接口地址、模型名'),
            _bullet('自动云备份配置：你自行填写的云存储地址、账号与密钥（默认关闭）'),
            _bullet('可选云端分析配置与匿名身份：你填写的云端分析地址、同意开关，'
                '以及启用云端功能时生成的随机匿名设备号与令牌（不进备份）'),
            _p('以上数据默认全部保存在本机（SharedPreferences / 应用私有目录），'
                '**不会主动上传**，也不参与系统自动云备份；卸载应用即随之删除。'
                '换机或重装前，可到「功能中心 → 本机数据」把数据导出成备份文件带过去，'
                '也可以自行开启下方的「自动云备份」。'),
            _h('会向外发出的请求（只有下面五处，没有别的）'),
            _p('① **你自己**在「LLM 大模型 API 配置」里填好 API Key、接口地址、'
                '模型名三项并主动提问时，应用才会把你输入的**问题文本**、'
                '命中的原著片段与概念卡发送到你指定的那个接口。'
                '不填、断网或调用失败时，全部回答由本机引擎生成。'
                '该第三方接口的隐私处理由**你选择的模型提供方**负责。'),
            _p('② **安卓版查更新**：启动时（以及你在「关于」页手动点「检查更新」时），'
                '只向蓝奏云分享页查询公开的文件列表与安装包信息，用来判断有没有新版；'
                '有新版时点「去蓝奏云下载」会用浏览器打开该安装包的下载页，'
                '由你自行下载安装包并安装。'
                '查不到就当没有，不影响使用。'
                '这一步不查学习记录，也不发设备标识。介意的话断网即可，阅读与测验照常可用。'),
            _p('③ **网页版朗读**：语音合成请求只发往部署这个网页的那台服务，'
                '发送的内容是**要念的那一段原文与语速、音色参数**，'
                '不带设备标识、账号或学习记录。安卓版用系统自带语音引擎在本机合成，'
                '不会为此联网。'),
            _p('④ **自动云备份**（默认关闭）：只有你在「本机数据 → 自动云备份」里填写并开启后，'
                '应用才会直接连接**你自己填写的**坚果云 / WebDAV 或 S3 兼容存储，'
                '读取云端备份、合并后上传一份备份文件；上传内容包含上列学习记录与偏好设置，'
                '大模型 API Key 默认不含，只有你手动勾选「备份里包含 API Key」才会一并上传。'
                '服务器地址、账号与密钥只保存在本机；本应用没有官方云存储，也不经过本项目服务器。'),
            _p('⑤ **云端对话分析**（默认关闭、需你自行配置）：只有你在「学情看板 → 云端对话分析」里'
                '填写自己部署的服务地址、勾选同意并点「开始分析」后，才会向该地址发送脱敏后的'
                '**用户输入消息**、知识点掌握度摘要与匿名身份令牌。不会上传 AI 回答、选中原文或'
                '被拦截的消息；邮箱、链接、手机号、证件号会先替换为占位符。云端只做本次分析，'
                '不保存原始对话；结果仅在本页展示，点「合并到本机」才写入本机。首次使用时会生成'
                '随机匿名设备号，仅用于区分云端数据归属，不含姓名、邮箱、手机号；可在该页退出'
                '云端身份或删除云端学习记录。'),
            _p('除上面五处之外，本应用不向任何外部服务器发出请求。'
                '除云备份按你的配置向你自己的云存储发送备份文件与访问凭证、'
                '云端对话分析发送脱敏后的用户消息与匿名令牌外，其余请求中**都不包含**设备标识、'
                '手机号、位置、通讯录、账号信息或历史学习记录。'),
            _h('权限'),
            _p('本应用只申请以下几项系统权限：①**网络**（用于可选的在线模型调用、检查更新、自动云备份与云端对话分析）；'
                '②**安装未知应用**（安卓系统对「从应用内装包」的统一要求，'
                '只在你于应用内点「安装」时用到，不会静默安装）；'
                '③**前台服务与唤醒锁**（只用于原文「自动连续发声」时在后台、息屏后继续朗读：'
                '朗读期间通知栏会显示一条静音的「连续朗读中」通知，退出原文页或停止朗读即自动收起，'
                '不用于任何其他用途）。'
                '不申请相机、麦克风、通讯录、位置、存储、后台自启等任何权限。'),
            _h('如何删除数据'),
            _p('卸载应用即删除全部本地数据。也可在应用内「学习分析」等页面重置进度，'
                '或在系统设置中清除本应用数据。自动云备份的配置可在「本机数据 → 自动云备份」里'
                '点「清除配置」；云端已有的备份文件请在对应云存储里自行删除。'
                '若使用过云端对话分析，可在「学情看板 → 云端对话分析」里退出云端身份，'
                '或点「删除云端数据」清理该匿名身份在云端保存的学习记录（原始对话不会保存在云端）。'),
            _h('未成年人'),
            _p('本应用不面向未成年人单独提供服务，也不收集任何年龄信息。'),
          ]),
          _card('三、用户协议', [
            _bullet('本应用免费提供，供个人学习、教学与研究使用。'),
            _bullet('不得将本应用或其中的内容用于商业销售、付费分发、'
                '二次打包上架，或以本应用名义对外提供收费服务。'),
            _bullet('不得移除、遮挡应用内的来源与版权说明。'),
            _bullet('如需在公开出版物、课程或产品中引用本应用的导读与题目，'
                '请自行核对原著并注明出处。'),
          ]),
          _card('四、内容来源与版权说明', [
            _p('本应用内置 ${AppMeta.contentWorkCount} 部中文原著正文，'
                '均照录自可溯源的中文版本，**不改写、不伪造、不替代原文**；'
                '版本说明行、译注与按语一并保留。'),
            _p('书目里没有正文的条目只提供导读，界面上明确标注，'
                '**绝不冒充原文**；标注为「批判对象」的条目只作批判性引用，'
                '不进入正面学习路径。'),
            _h('关于著作权保护期'),
            _p('按《中华人民共和国著作权法》一般作品的保护期口径'
                '（作者终生加死亡后五十年，截止于第五十年的 12 月 31 日），'
                '内置书目的作者绝大多数已过保护期。'),
            _p('**需要特别提示的两项**：毛泽东（1976 年 9 月逝世）与'
                '周恩来（1976 年 1 月逝世）的著作，按同一口径的保护期'
                '**至 2026 年 12 月 31 日届满**，2027 年 1 月 1 日起进入公有领域。'),
            if (pending > 0)
              _p('本应用收录的这两位作者的 **$pending 部**作品，'
                  '在 2026 年 12 月 31 日之前仍处于著作权保护期内；'
                  '本页只作事实说明，不主张任何权利。')
            else
              _p('这两位作者的 ${AppMeta.copyrightPendingCount} 部作品已于 '
                  '2027 年 1 月 1 日起进入公有领域；'
                  '特定译本、版式与专有出版等邻接权利仍按下列说明单独核对。'),
            _p('此外，特定译本的**译者权利**、特定版本的**版式设计权利**与'
                '出版社的**专有出版权**是独立于原作者著作权的另一层权利，'
                '不因原作者保护期届满而消失，需逐项核对。'),
            _p('本应用对上述正文**不主张任何权利**，也不能就正文向任何人授权；'
                '正文的权利始终属于各作者、译者与出版者。'),
            _p('**异议处理**：著作权人、译者或出版者如认为本应用收录的作品'
                '超出可接受范围，请通过应用「关于」页所示的项目仓库提交 Issue'
                '（或在页末联系方式中告知），并附作品名与权利依据；'
                '收到有效通知后，本应用承诺在**七日内移除相关作品**。'),
            _p('**上述为事实说明，不构成法律意见。**'
                '公开分发前请就具体书目咨询专业人士。'),
          ]),
          _card('五、AI 生成内容提示', [
            _p('应用内标注「本机引擎」或「在线模型」的回答**均为 AI 生成内容**，'
                '不是原著原文，也不是人工审定的结论，可能不准确。'
                '正式引用请回到原文核对。'),
            _p('涉及原著内容时，回答下方提供「相关原文」入口，'
                '可直接跳到对应段落逐字比对。'),
            _p('模型可能产生错误或虚构内容（俗称「幻觉」），'
                '请勿把 AI 回答当作原著引文使用。'),
          ]),
          _card('六、版本与异议处理', [
            // 未配置运营者时**不展示**「未配置」占位 —— 对使用者来说那是开发者待办，
            // 不是需要他关心的信息。有配置就如实展示，没有就只说版本与异议渠道。
            if (AppMeta.operatorConfigured) ...[
              _row('运营者', AppMeta.operatorName),
              if (AppMeta.operatorEmail.isNotEmpty) _row('联系邮箱', AppMeta.operatorEmail),
              if (AppMeta.appFilingNo.isNotEmpty) _row('APP 备案号', AppMeta.appFilingNo),
            ],
            _row('本页版本', AppMeta.contentNoticeVersion),
            const SizedBox(height: 8),
            Text(
              AppMeta.operatorEmail.isNotEmpty
                  ? '如对本页内容有异议（含版权问题），请通过上述邮箱联系。'
                  : '如对本页内容有异议（含版权问题），请通过应用「关于」页所示的项目仓库'
                      '提交 Issue，并附作品名与权利依据。',
              style: TextStyle(fontSize: 11.5, height: 1.65, color: AppColors.ink500),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _card(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(title,
                style: TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink700)),
          ),
          ...children,
        ]),
      );

  Widget _h(String t) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(t,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink700)),
      );

  Widget _p(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: _Rich(t),
      );

  Widget _bullet(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 5, left: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('· ', style: TextStyle(fontSize: 12.5, color: AppColors.ink400)),
          Expanded(child: _Rich(t)),
        ]),
      );

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 84,
            child: Text(label, style: TextStyle(fontSize: 12, color: AppColors.ink400)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(fontSize: 12.5, height: 1.5, color: AppColors.ink700)),
          ),
        ]),
      );
}

/// 极简粗体标记：`**xxx**` 渲染为加粗。避免为几条法务文案额外引依赖。
/// 法律页正文：走 [RichBold]，`**xxx**` 渲染为加粗（与 D195 统一一个实现）。
class _Rich extends StatelessWidget {
  final String text;
  const _Rich(this.text);

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return RichBold(
        text,
        style: TextStyle(fontSize: 12.5, height: 1.7, color: AppColors.ink500),
        boldStyle: TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink700),
      );
  }
}
