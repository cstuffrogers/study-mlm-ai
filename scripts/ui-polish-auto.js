#!/usr/bin/env node
'use strict';
/**
 * ui-polish-auto.js —— 需求 → 工具/模式/主题/品牌 自动分诊，并启动 claude-scene ui-polish。
 *
 * 为什么放这里而不改 claude-scene 全局包：
 *   - 全局包 npm 升级即被覆盖，且引擎刻意不「替你猜」（auto 语义是「别打断我」，不是「替我选」）。
 *   - 这里把「按需求选工具」的判断做成一个独立、可审阅、可演进的分诊器，跑在场景之前，
 *     用显式 flag 启动，等于把「选择」这一步前置，不违反引擎设计。
 *
 * 用法:
 *   node scripts/ui-polish-auto.js --requirement "<需求描述>" [--target <项目根>] [--dry-run]
 *   node scripts/ui-polish-auto.js "想要像 Stripe 那样的企业后台" --dry-run
 *
 * 参数:
 *   --requirement <文本>   需求描述（也可用位置参数传入）
 *   --target <路径>        要检查的项目根（默认 process.cwd()）
 *   --dry-run / --no-launch  只打印分诊结论与将要执行的命令，不真正启动
 *   --help                 帮助
 */

const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');

const THEME_CHOICES = ['daisyui', 'animal-island', 'custom', 'huashu', 'awm-brand', 'liquid-glass'];
const MODES = ['ui_polish', 'design_only', 'brand_system', 'impeccable', 'landing_page'];
// Awesome Design MD 里可直接 --brand 指定的精选品牌（与引擎 BRANDS_DIR 精选一致）
const KNOWN_BRANDS = ['stripe', 'apple', 'airbnb', 'vercel', 'notion', 'github', 'supabase', 'figma', 'spotify', 'shopify', 'discord', 'slack', 'uber', 'linear'];

const HELP = `ui-polish-auto.js —— 按需求自动分诊 UI 工具

用法:
  node scripts/ui-polish-auto.js --requirement "<需求描述>" [--target <项目根>] [--dry-run]

参数:
  --requirement <文本>   需求描述（也可用位置参数）
  --target <路径>        要检查的项目根（默认当前目录）
  --dry-run              只打印分诊结论，不启动 claude-scene
  --help                 显示本帮助
`;

function parseArgs(argv) {
  const opts = { requirement: '', target: process.cwd(), dryRun: false, positional: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--requirement' || a === '-r') { opts.requirement = argv[++i] ?? ''; continue; }
    if (a.startsWith('--requirement=')) { opts.requirement = a.slice('--requirement='.length); continue; }
    if (a === '--target' || a === '-t') { opts.target = argv[++i] ?? opts.target; continue; }
    if (a.startsWith('--target=')) { opts.target = a.slice('--target='.length); continue; }
    if (a === '--dry-run' || a === '--no-launch') { opts.dryRun = true; continue; }
    if (a === '--help' || a === '-h') { opts.help = true; continue; }
    opts.positional.push(a);
  }
  if (!opts.requirement && opts.positional.length) opts.requirement = opts.positional.join(' ');
  return opts;
}

/** 探测项目技术栈：Flutter / Web(React/Vue) / 其他 */
function detectStack(target) {
  const pubspec = ['pubspec.yaml', path.join('frontend', 'pubspec.yaml'), path.join('lib', 'pubspec.yaml')]
    .map((p) => path.join(target, p)).find((p) => fs.existsSync(p));
  if (pubspec) return { kind: 'flutter', file: pubspec };

  const pkg = ['package.json', path.join('frontend', 'package.json'), path.join('web', 'package.json')]
    .map((p) => path.join(target, p)).find((p) => fs.existsSync(p));
  if (pkg) {
    try {
      const pkgJson = JSON.parse(fs.readFileSync(pkg, 'utf8'));
      const deps = { ...(pkgJson.dependencies || {}), ...(pkgJson.devDependencies || {}) };
      const hasReact = deps.react || deps['react-dom'] || deps['next'];
      const hasVue = deps.vue || deps['nuxt'];
      if (hasReact || hasVue) return { kind: 'web', file: pkg };
      return { kind: 'web', file: pkg, note: 'Web 但未检测到 React/Vue' };
    } catch (e) {
      return { kind: 'web', file: pkg, note: 'package.json 解析失败' };
    }
  }
  return { kind: 'unknown' };
}

/** 从文本里找出提到的已知品牌 */
function matchBrand(text) {
  const lower = text.toLowerCase();
  for (const b of KNOWN_BRANDS) {
    if (lower.includes(b)) return b;
  }
  return null;
}

/**
 * 分诊核心：需求文本 → { modes, theme, brand, rationale, warnings }
 * 规则按「意图优先级」排列，命中即定。
 */
function classify(requirement, stack) {
  const text = requirement || '';
  const warnings = [];

  // —— 第一步：看技术栈，这比关键词更根本 ——
  if (stack.kind === 'flutter') {
    warnings.push('检测到 Flutter/Dart 项目：DaisyUI/Huashu/Impeccable/Open Design 均按 Web(JSX/TSX/CSS) 设计，组件与 token 不会直接落到 Flutter 上。');
    warnings.push('建议仅取「Impeccable 反模式清单 + Huashu 五维评审」当人工评审标尺，配合项目已有的 d188~d219 渲染门禁用；若要跑场景，组件落点会大量跳过。');
    return {
      modes: ['ui_polish', 'impeccable'],
      theme: 'huashu',
      brand: null,
      rationale: 'Flutter 项目：Web 工具不直接适用，走「评审标尺」路线（Huashu 评分 + Impeccable 规则），不追求组件级落地。',
      warnings,
    };
  }
  if (stack.kind === 'web') {
    warnings.push(...(stack.note ? [stack.note] : []));
  } else {
    warnings.push('未能识别技术栈，按通用 Web 推荐。');
  }

  // —— 第二步：品牌复刻意图（最具体，优先）——
  const brand = matchBrand(text);
  if (brand || /品牌|对标|参照|复刻|像.*一样|模仿|企业|商务|可信赖|SaaS|官网风格/.test(text)) {
    if (brand) {
      return {
        modes: ['brand_system', 'ui_polish'],
        theme: 'awm-brand',
        brand,
        rationale: `识别到品牌复刻意图（${brand}），走 Open Design 真实品牌设计语言路线。`,
        warnings,
      };
    }
    // 有品牌意图但没有具体品牌名 —— 引擎要求具体品牌，不能空跑
    return {
      modes: ['ui_polish', 'impeccable'],
      theme: 'huashu',
      brand: null,
      rationale: '识别到品牌/商务风格意图，但未指明具体品牌。Open Design 需要具体品牌，先按「专业风 + 高完成度」走 Huashu + Impeccable；要复刻某品牌请加 --brand 指定。',
      warnings: [...warnings, '未检测到具体品牌名：如需精确复刻某品牌，请用 --brand <名称> 指定（如 --brand stripe）。'],
    };
  }

  // —— 第三步：落地页/营销/演示 ——
  if (/落地页|营销页|官网|首页|演示|展示|原型|预览|deck|宣传|邀请页|活动页|信息图/.test(text)) {
    return {
      modes: ['ui_polish', 'landing_page'],
      theme: 'huashu',
      brand: null,
      rationale: '识别到落地页/展示类需求，走 Huashu 风格库 + landing_page 场景，产出更有记忆点的页面。',
      warnings,
    };
  }

  // —— 第四步：打磨现有界面、去 AI 味、生产就绪 ——
  if (/打磨|优化界面|改界面|AI味|高级感|质感|细节|生产就绪|质量|反模板|重做|好看|优雅/.test(text)) {
    return {
      modes: ['ui_polish', 'impeccable'],
      theme: 'huashu',
      brand: null,
      rationale: '识别到「打磨/去 AI 味/提升质感」需求，走 Impeccable 反模式清单 + Huashu 评审，重点在质量而非换主题。',
      warnings,
    };
  }

  // —— 第五步：想要快速、通用、统一、别太折腾 ——
  if (/快速|统一|主题|组件库|简单|通用|别太折腾|省事|直接用|现成/.test(text)) {
    return {
      modes: ['ui_polish'],
      theme: 'daisyui',
      brand: null,
      rationale: '识别到「快速统一、现成组件」需求，走 DaisyUI 现成主题，最省事。',
      warnings,
    };
  }

  // —— 第六步：想要独特风格、差异化、灵感 ——
  if (/独特|差异化|风格|灵感|创新|别千篇一律|有个性的|设计感/.test(text)) {
    return {
      modes: ['ui_polish', 'design_only'],
      theme: 'huashu',
      brand: null,
      rationale: '识别到「独特风格/差异化」需求，走 Huashu 40 风格库探索 + design_only，产出有设计感的方向。',
      warnings,
    };
  }

  // —— 兜底：引擎自身默认（ui_polish + impeccable）——
  return {
    modes: ['ui_polish', 'impeccable'],
    theme: 'huashu',
    brand: null,
    rationale: '需求意图不明确，采用引擎默认路线：ui_polish + Impeccable，稳健打磨。',
    warnings,
  };
}

function buildCommand(decision, opts) {
  const flags = ['start', 'ui-polish', '--auto'];
  if (decision.modes.length) flags.push('--mode', decision.modes.join(','));
  if (decision.theme) flags.push('--theme', decision.theme);
  if (decision.brand) flags.push('--brand', decision.brand);
  if (opts.target && opts.target !== process.cwd()) flags.push('--target', opts.target);
  return { cmd: 'claude-scene', args: flags };
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help) { process.stdout.write(HELP); return; }
  if (!opts.requirement) {
    process.stderr.write('错误：缺少 --requirement 需求描述。\n\n' + HELP);
    process.exit(2);
  }

  const target = path.resolve(opts.target);
  const stack = detectStack(target);
  const decision = classify(opts.requirement, stack);
  const { cmd, args } = buildCommand(decision, opts);

  console.log('── ui-polish 自动分诊 ────────────────────────────────');
  console.log(`需求   : ${opts.requirement}`);
  console.log(`技术栈 : ${stack.kind}${stack.file ? ' (' + path.relative(target, stack.file) + ')' : ''}`);
  console.log(`推荐模式: ${decision.modes.join(', ')}`);
  console.log(`推荐主题: ${decision.theme}${decision.brand ? ' + 品牌 ' + decision.brand : ''}`);
  console.log(`理由   : ${decision.rationale}`);
  if (decision.warnings.length) {
    console.log('提示   :');
    for (const w of decision.warnings) console.log('  - ' + w);
  }
  console.log('──────────────────────────────────────────────────────');
  console.log(`将执行: ${cmd} ${args.join(' ')}`);
  console.log('');

  if (opts.dryRun) {
    console.log('（--dry-run：仅打印，未启动）');
    return;
  }

  const child = spawn(cmd, args, { stdio: 'inherit', shell: true, cwd: process.cwd() });
  child.on('error', (err) => {
    process.stderr.write('\n启动 claude-scene 失败：' + err.message + '\n');
    process.exitCode = 1;
  });
  child.on('close', (code) => { process.exitCode = code ?? 0; });
}

main();
