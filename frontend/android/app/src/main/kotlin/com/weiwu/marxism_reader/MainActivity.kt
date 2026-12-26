package com.weiwu.marxism_reader

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Locale
import java.util.zip.ZipInputStream

/**
 * 安卓原生 TTS（系统 TextToSpeech 引擎，离线可用）。
 *
 * 通道：[xxmz/tts]
 *   init     -> {ready: Boolean, chinese: Boolean, engine: String?, voice: String?}
 *   speak    -> 参数 {text: String, id: String, rate: Double, pitch: Double}，返回 Boolean（引擎是否接受）
 *   stop     -> null
 *   voices   -> {voices: [{name, label, locale, quality, network, gender}], current: String?}
 *   setVoice -> 参数 {name: String}（空串 = 恢复引擎默认），返回 Boolean
 *
 * 「语音包设置」页（功能中心）靠 voices / setVoice 列出本机已装的中文语音并让用户挑选；
 * pitch 用于「温柔女声 / 广播员男声」这类风格预设（音色取决于装了哪些语音包，
 * 音调语速由 App 侧预设决定，见 lib/services/tts_settings.dart）。
 * 回调用 invokeMethod("done", id) 通知 Dart 侧朗读结束，用于熄灭喇叭高亮。
 *
 * 另一条通道 [xxmz/app]（应用内更新）：
 *   installApk -> 参数 {path: String}，返回 Boolean（是否成功唤起系统安装器）。
 *                 Android 7+ 只接受 content:// URI，这里用 FileProvider 转换；
 *                 见 AndroidManifest.xml 的 <provider> 与 res/xml/file_paths.xml。
 *
 * 要点：
 *  · 单机版没有后端，朗读只能靠系统语音包，因此这条通道是「喇叭按钮」能否出现的关键；
 *  · 长文本按句读切段后 QUEUE_ADD 续播，避免超过引擎单次长度上限被截断；
 *  · 通知声/提示音会抢走音频焦点，打断朗读，部分引擎顺带把 setVoice 的音色丢回默认：
 *    所以「每段开头」都检一次音色（ensureVoice），被真打断时从断点续播一次
 *    （resumeAfterInterruption），否则跨页也只能听到「突然变声 / 突然静音」；
 *  · 引擎初始化是异步的，未就绪时 speak 直接返回 false，Dart 侧不会卡在高亮状态。
 */
class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var chinese = false
    private var channel: MethodChannel? = null

    /** 本地语音包（sherpa-onnx wav）的播放通道与播放器。 */
    private var sherpaAudio: MethodChannel? = null

    /** 主力播放器：AudioTrack 直接喂 PCM16（不经过容器的解封装）。 */
    private var sherpaTrack: AudioTrack? = null
    /** 兜底播放器：系统的 media 框架解 WAV 容器。 */
    private var sherpaPlayer: MediaPlayer? = null
    /** 播放代数：stop / 换句后旧的「播完了」回调不能再算数。 */
    private var sherpaPlaySeq = 0

    /** 从文件导入语音包（SAF 选 zip + 流式解压）的通道与挂起的请求。 */
    private var voicePackCh: MethodChannel? = null
    private var pendingPackResult: MethodChannel.Result? = null
    private var pendingPackOutDir: String? = null
    private var pendingPackMaxBytes: Long = 320L * 1024 * 1024
    private val pickPackRequest = 4711

    /** 导入书籍（选本机文件）的通道与挂起请求。 */
    private var importDocCh: MethodChannel? = null
    private var pendingImportResult: MethodChannel.Result? = null
    private var pendingImportMaxBytes: Long = 64L * 1024 * 1024
    private val pickDocRequest = 4712

    /**
     * 本次朗读的**最后一段** utteranceId（形如 `reader-auto-work-3#7`）。
     *
     * 为什么存完整 id 而不是「最后一段的下标」：旧写法拿「最后一段下标」当开关，
     * 还要求它大于 0；而**单段朗读的最后一段下标就是 0**，
     * 于是单段朗读永远不通知 Dart。
     * 阅读器一页通常不到 1200 字，正好都走单段分支 → 一页念完既不高亮复位、
     * 也不接下一页，表现就是「连续朗读读完一页就停了」。
     */
    private var lastUtteranceId: String? = null

    /** 当前选中的语音包名（null = 引擎默认）。 */
    private var voiceName: String? = null

    /** 音调，供「温柔女声 / 广播员男声」等风格预设使用。 */
    private var pitch = 1.0f

    /**
     * 暂停状态的存档（Android 的 TextToSpeech 没有 pause/resume，只能停引擎重念）。
     *
     * 做法：暂停时停掉引擎，把「当前这一段还没念完的原文」存起来；
     * 继续时用同一个 id 从这段开头接着念（引擎只能按段停，做不到按字续）。
     */
    private var pausedText: String? = null
    private var pausedId: String? = null

    /** 最近一次 speak 的分段与进度，暂停时据此算出剩余的原文。 */
    private var speakingChunks: List<String> = emptyList()
    private var speakingIndex = 0

    /**
     * 下一次要投给引擎的分段下标（分批投喂，见 enqueueBatch）。
     */
    private var queueNext = 0

    /**
     * 本批里最后一个被引擎接下的分段下标（有分段被拒时用它判断「本批念完了」）。
     */
    private var batchLastAccepted = -1

    /**
     * 一次投给引擎的分段数。
     *
     * 为什么不是一次全投：`splitForTts` 按 ~800 字切一段，一页长文 + 断点续播
     * 可能一下投出几十段；个别引擎/机型对宿主队列长度有限制，超了会把多余的分段
     * 悄悄丢掉（speak 返回成功，却既不 onStart 也不 onError），用户看到的就是
     * 喇叭一直亮着、一点声音也没有（D286）。10 段 ≈ 2000 字，念完一批再投下一批，
     * 队列永远是短的，听感上仍然连贯（本批最后一段念完才续投）。
     */
    private val ttsBatchSize = 10
    private var currentRate = 1.0f

    /** 最近一次 onStart 的时刻（ms）。用来区分「真的被外部打断」和「引擎自己接着念」。 */
    private var lastStartMs = 0L

    /**
     * 朗读任务代数：每开一次新的朗读（speakNow）就 +1。
     *
     * 打断续播是「延迟 0.35 秒后再开口」，这段窗口里用户完全可能已经：
     * 自己点了停止、换了页、或暂停后又继续。代 数变了就说明已经开了一轮新的，
     * 不能再拿旧的分段去补播——否则会跟新任务叠着念。
     */
    private var speakSeq = 0

    /**
     * 被外部打断后多久续播。
     *
     * 通知声/提示音通常一两秒，立即开口会被它压掉或者两路混在一起；
     * 350ms 是实测「不显得像卡住」又「不会撞上提示音」的折中。
     */
    private val interruptionResumeDelayMs = 350L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "xxmz/tts")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> {
                    ensureTts { result.success(statusMap()) }
                }
                "status" -> result.success(statusMap())
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                    val pit = (call.argument<Double>("pitch") ?: 1.0).toFloat()
                    val id = call.argument<String>("id") ?: "__default__"
                    if (text.isBlank() || !ready) {
                        result.success(false)
                    } else {
                        pitch = pit
                        result.success(speakNow(text, id, rate))
                    }
                }
                "stop" -> {
                    // 先把「等哪一段」清掉：engine.stop() 之后可能还有迟到的 onDone，
                    // 不清会让它去通知一个已经被停掉的任务，把连续朗读错接回去。
                    lastUtteranceId = null
                    clearPaused()
                    tts?.stop()
                    result.success(null)
                }
                "pause" -> {
                    // 停引擎但记住「当前这段还没念完的原文」，继续时从这里接上。
                    // 必须先清 lastUtteranceId：stop() 之后若有迟到的 onDone，
                    // 不清就会误报「这一页念完了」，连续朗读在暂停中自己翻页。
                    val id = lastUtteranceId?.substringBeforeLast('#')
                    if (id != null && speakingChunks.isNotEmpty()) {
                        val from = speakingIndex.coerceIn(0, speakingChunks.size - 1)
                        pausedText = speakingChunks.drop(from).joinToString("")
                        pausedId = id
                        lastUtteranceId = null
                        tts?.stop()
                    }
                    result.success(null)
                }
                "resume" -> {
                    val text = pausedText
                    val id = pausedId
                    clearPaused()
                    if (text.isNullOrBlank() || id == null) {
                        // 没存档（或本来就没在念）：什么都不做，由 Dart 侧自行处理
                        result.success(null)
                    } else {
                        result.success(speakNow(text, id, currentRate))
                    }
                }
                "voices" -> {
                    // 必须先 ensureTts：用户从别处进「语音包设置」时引擎可能还没初始化，
                    // 此时 engine.voices 还是 null，界面就会显示「一个语音包都没有」
                    // （用户实报的现象）。初始化后立刻回同一份结果，不用再点「重新读取」。
                    ensureTts {
                        result.success(
                            mapOf(
                                "voices" to voiceList(),
                                "current" to voiceName,
                                "ready" to ready,
                                "chinese" to chinese,
                                "all" to (tts?.voices?.size ?: 0),
                                "engine" to tts?.engines?.firstOrNull()?.name,
                            )
                        )
                    }
                }
                "setVoice" -> {
                    val name = call.argument<String>("name") ?: ""
                    val ok = applyVoice(name)
                    if (ok) voiceName = name.ifBlank { null }
                    result.success(ok)
                }
                "keepAlive" -> {
                    // 连续朗读的后台保活：起/收 ReadingKeepAliveService（见其注释）。
                    setReadingKeepAlive(call.argument<Boolean>("on") == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        val appCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "xxmz/app")
        appCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "installApk" -> {
                    val path = call.argument<String>("path") ?: ""
                    result.success(installApk(path))
                }
                // 本机是否 64 位：蓝奏云那份只含 arm64 的包，32 位机装了会
                // INSTALL_FAILED_NO_MATCHING_ABIS，Dart 侧据此退回 GitHub 通用包。
                "is64Bit" -> result.success(Build.SUPPORTED_64_BIT_ABIS.isNotEmpty())
                else -> result.notImplemented()
            }
        }

        // ---- 本地语音包（sherpa-onnx）的播放通道 ----
        // 合成在 Dart 侧的独立 isolate 里做（FFI 同步阻塞，不能占主线程），
        // 生成的 wav 交给这里播（首选 AudioTrack 喂裸 PCM，MediaPlayer 兜底）；
        // 播完回 `done`、播不出来回 `failed`，Dart 侧才接下一句。
        // 为什么不用系统 TTS 播：很多手机**根本没有** TTS 引擎，这正是本功能的出发点。
        val audioCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "xxmz/audio")
        sherpaAudio = audioCh
        audioCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    val path = call.argument<String>("path") ?: ""
                    val id = call.argument<String>("id") ?: ""
                    @Suppress("UNCHECKED_CAST")
                    result.success(playSherpaAudio(path, id) as Map<String, Any>)
                }
                "stop" -> {
                    stopSherpaAudio()
                    result.success(null)
                }
                "pause" -> result.success(pauseSherpaAudio())
                "resume" -> result.success(resumeSherpaAudio())
                else -> result.notImplemented()
            }
        }

        // ---- 从文件导入语音包（网盘/浏览器下好的 zip）----
        // 为什么不放在 App 内直接连网盘下：蓝奏云单文件上限 100 MB（三个大包放不进去）、
        // 分享页是动态签名直链、且不认 Range（断点续传失效）。让用户用浏览器/网盘客户端
        // 下好 zip 再导入，速度与续传都由下载器负责，App 只负责解压 + 核对 + 装。
        val packCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "xxmz/voicepack")
        voicePackCh = packCh
        packCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickZip" -> {
                    val outDir = call.argument<String>("outDir") ?: ""
                    val maxBytes = (call.argument<Number>("maxBytes")?.toLong()
                        ?: (320L * 1024 * 1024))
                    when {
                        outDir.isBlank() ->
                            result.error("bad_out", "解压目录为空", null)
                        pendingPackResult != null ->
                            result.error("busy", "上一次导入还没结束，稍等一下", null)
                        else -> {
                            pendingPackResult = result
                            pendingPackOutDir = outDir
                            pendingPackMaxBytes = maxBytes
                            startPackPicker()
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // ---- 导入书籍：系统文件选择器 ----
        // 为什么走原生：安卓侧没有 Dart 的「选本机文件」实现，只能借 SAF；
        // 网页版走 <input type=file>（见 import_pick_web.dart），两端各走各的路。
        // 这里只负责把字节捞上来，解析（pdf/mobi/epub/docx）全在 Dart 层做。
        val docCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "xxmz/import")
        importDocCh = docCh
        docCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickDocument" -> {
                    val maxBytes = call.argument<Number>("maxBytes")?.toLong()
                        ?: (64L * 1024 * 1024)
                    if (pendingImportResult != null) {
                        result.error("busy", "上一次选择还没结束，稍等一下", null)
                    } else {
                        pendingImportResult = result
                        pendingImportMaxBytes = maxBytes
                        startDocumentPicker()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---- 导入书籍：系统文件选择器 ----

    private fun startDocumentPicker() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            // mobi / epub 在老文件管理器上报表的 MIME 五花八门，兜上 octet-stream，
            // 否则用户在列表里根本看不到自己的书。
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf(
                    "text/plain",
                    "text/html",
                    "application/pdf",
                    "application/epub+zip",
                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                    "application/octet-stream",
                ),
            )
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, pickDocRequest)
        } catch (e: Exception) {
            finishDocPick(null, null, "打不开系统的文件选择器：${e.message}")
        }
    }

    /**
     * 读出用户选的文件：显示名 + 全部字节。
     *
     * 超过 [maxBytes] 立即中止：一本几百 MB 的扫描 PDF 整份读进内存会把低端机杀掉，
     * 而这个上限只是为了拦住明显不合理的文件，正常电子书远小于它。
     * 返回 (名字, 字节, 错误)，三者只有一个是「有效」的组合：字节非空即成功。
     */
    private fun readPickedDocument(uri: Uri, maxBytes: Long): Triple<String?, ByteArray?, String?> {
        var name = "导入的书"
        try {
            contentResolver.query(uri, null, null, null, null)?.use { c ->
                val i = c.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                if (i >= 0 && c.moveToFirst()) {
                    val v = c.getString(i)
                    if (!v.isNullOrBlank()) name = v
                }
            }
        } catch (_: Exception) {
            // 拿不到显示名不影响导入：书名还可以从文件内容里取
        }
        return try {
            val bytes = contentResolver.openInputStream(uri)?.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val chunk = ByteArray(64 * 1024)
                var total = 0L
                while (true) {
                    val n = input.read(chunk)
                    if (n <= 0) break
                    total += n
                    if (total > maxBytes) {
                        throw IllegalStateException(
                            "文件太大（超过 ${maxBytes / 1024 / 1024} MB），先拆分再导入"
                        )
                    }
                    out.write(chunk, 0, n)
                }
                out.toByteArray()
            }
            if (bytes == null) Triple(name, null, "读不到文件内容")
            else Triple(name, bytes, null)
        } catch (e: Exception) {
            Triple(name, null, e.message ?: "读文件失败")
        }
    }

    private fun finishDocPick(name: String?, bytes: ByteArray?, error: String?) {
        val r = pendingImportResult ?: return
        pendingImportResult = null
        Handler(Looper.getMainLooper()).post {
            when {
                error != null -> r.error("io", error, null)
                bytes == null -> r.success(null) // 用户取消：Dart 侧当作「没做」，不报错
                else -> r.success(
                    mapOf("name" to (name ?: "导入的书"), "bytes" to bytes, "size" to bytes.size)
                )
            }
        }
    }

    // ---- 从文件导入语音包：系统文件选择器 + 解压 ----

    private fun startPackPicker() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            // 不同文件管理器给 zip 报的 MIME 不一样，三种都放行，否则用户选不中文件
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf(
                    "application/zip",
                    "application/x-zip-compressed",
                    "application/octet-stream",
                ),
            )
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, pickPackRequest)
        } catch (e: Exception) {
            finishPackPick(null, "打不开系统的文件选择器：${e.message}")
        }
    }

    /**
     * 解压语音包 zip 到 [outDirPath]。
     *
     * 三个要点：
     *  · 流式解压（ZipInputStream），内存只占几十 KB —— 整包读进内存的话 120 MB 的包会把低端机杀掉；
     *  · 只落地**文件名**（丢掉 zip 里的目录层级）：网盘里下的常见 `<仓库名>/<仓库名>.onnx` 多一层目录，
     *    而 Dart 侧就是按文件名认型号的，落地时拍平最省事；
     *  · 总解压量超过 [maxBytes] 立刻中止（防 zip 炸弹 / 防把手机塞满），这是安全阀不是限速。
     */
    private fun unzipVoicePack(uri: Uri, outDirPath: String, maxBytes: Long): UnzipOutcome {
        val out = File(outDirPath)
        if (!out.exists() && !out.mkdirs()) {
            return UnzipOutcome(null, "解压目录建不出来：$outDirPath", 0)
        }
        var total = 0L
        var entries = 0
        val stream = try {
            contentResolver.openInputStream(uri)
        } catch (e: Exception) {
            null
        } ?: return UnzipOutcome(null, "读不到这个文件（可能没有访问权限）", 0)
        try {
            stream.use { ins ->
                ZipInputStream(BufferedInputStream(ins)).use { zip ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        var entry: java.util.zip.ZipEntry? = null
                        try {
                            entry = zip.nextEntry
                        } catch (e: Exception) {
                            // 截断的 zip 常常在这里抛：明确告诉用户重下，而不是装个半截
                            return UnzipOutcome(null, "这个文件不是完整的 zip（${e.message}）", entries)
                        }
                        if (entry == null) break
                        if (entry.isDirectory) {
                            zip.closeEntry()
                            continue
                        }
                        // 只取最后一段文件名：路径穿越（../）与多余目录层级一起挡掉
                        // 92.toChar() 就是反斜杠：zip 条目里两种分隔符都见过，直接在源码里写反斜杠容易被打字/转义搞错
                        val base = entry.name.substringAfterLast('/').substringAfterLast(92.toChar())
                        if (base.isEmpty() || base == "." || base == ".." || looksUnsafe(base)) {
                            zip.closeEntry()
                            continue
                        }
                        val target = File(out, base)
                        target.outputStream().use { os ->
                            while (true) {
                                val n = zip.read(buf)
                                if (n <= 0) break
                                total += n
                                if (total > maxBytes) {
                                    return UnzipOutcome(
                                        null,
                                        "压缩包解压后超过 ${maxBytes / 1024 / 1024} MB，已中止导入",
                                        entries,
                                    )
                                }
                                os.write(buf, 0, n)
                            }
                        }
                        zip.closeEntry()
                        entries++
                    }
                }
            }
        } catch (e: Exception) {
            return UnzipOutcome(null, "解压失败：${e.message}", entries)
        }
        if (entries == 0) return UnzipOutcome(null, "这个 zip 里没有文件（下载可能没完成）", 0)
        return UnzipOutcome(outDirPath, null, entries)
    }

    /** 文件名里带控制字符的一律跳过（落地前已取 basename，这里只兜底）。 */
    private fun looksUnsafe(name: String): Boolean {
        for (c in name) if (c.code < 0x20) return true
        return false
    }

    private fun finishPackPick(dir: String?, error: String?, entries: Int = 0) {
        val r = pendingPackResult ?: return
        pendingPackResult = null
        pendingPackOutDir = null
        Handler(Looper.getMainLooper()).post {
            if (error != null) {
                r.error("io", error, null)
            } else if (dir == null) {
                r.success(null) // 用户取消：Dart 侧当作「没做」，不报错
            } else {
                r.success(mapOf("dir" to dir, "entries" to entries))
            }
        }
    }

    /**
     * 系统文件选择器的回调（SAF 只能走这个旧入口，FlutterActivity 没有
     * ActivityResultContracts 的封装）。
     *
     * 解压必须放后台线程：120 MB 的包在主线程解，界面会僵十几秒甚至 ANR。
     */
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == pickDocRequest) {
            val uri = if (resultCode == RESULT_OK) data?.data else null
            if (uri == null) {
                finishDocPick(null, null, null)
                return
            }
            val maxBytes = pendingImportMaxBytes
            Thread {
                val (name, bytes, err) = readPickedDocument(uri, maxBytes)
                finishDocPick(name, bytes, err)
            }.start()
            return
        }
        if (requestCode == pickPackRequest) {
            val uri = if (resultCode == RESULT_OK) data?.data else null
            if (uri == null) {
                finishPackPick(null, null)
                return
            }
            val outDir = pendingPackOutDir ?: ""
            val maxBytes = pendingPackMaxBytes
            if (outDir.isEmpty()) {
                finishPackPick(null, "解压目录为空")
                return
            }
            Thread {
                val outcome = unzipVoicePack(uri, outDir, maxBytes)
                finishPackPick(outcome.dir, outcome.error, outcome.entries)
            }.start()
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private data class UnzipOutcome(val dir: String?, val error: String?, val entries: Int)

    /**
     * 播放一段本地合成的 wav。
     *
     * 为什么不是 MediaPlayer 一把梭（1.7.24 之前的做法）：WAV 要靠系统的 media 框架
     * （Stagefright）去解封装，个别机型/ROM 上 `prepare()` 直接抛 IOException，于是每一句
     * 都「打不开这段音频」，整页静音。AudioTrack 拿的是裸 PCM16，不经过容器解析，
     * 只要采样率/声道对就能出声；所以先用它，MediaPlayer 只做兜底。
     *
     * @return `{ok: Boolean, engine: String?, reason: String?, detail: String?}`
     *   —— 失败时 `reason` 是给用户看的一句中文，`detail` 是技术细节（只进朗读诊断）。
     */
    private fun playSherpaAudio(path: String, id: String): Map<String, Any> {
        stopSherpaAudio()
        if (path.isBlank()) {
            return mapOf("ok" to false, "reason" to "没有给出要播放的音频", "detail" to "path blank")
        }
        val file = File(path)
        if (!file.exists()) {
            return mapOf(
                "ok" to false,
                "reason" to "这段语音没生成出来（音频文件不在）",
                "detail" to "missing: $path",
            )
        }
        // 44 字节是 WAV 头的最小长度；比它还小说明文件没写完
        if (file.length() <= 44L) {
            return mapOf(
                "ok" to false,
                "reason" to "这段语音是空的（没有声音数据）",
                "detail" to "tiny: ${file.length()}B",
            )
        }
        val seq = ++sherpaPlaySeq
        var detail = ""
        try {
            val track = playWithAudioTrack(file, id, seq)
            if (track != null) {
                sherpaTrack = track
                return mapOf("ok" to true, "engine" to "audiotrack")
            }
            detail = "audiotrack: unavailable (header/format)"
        } catch (e: Throwable) {
            detail = "audiotrack: " + describeError(e)
        }
        try {
            playWithMediaPlayer(file, id, seq)
            return mapOf("ok" to true, "engine" to "mediaplayer", "detail" to detail)
        } catch (e: Throwable) {
            return mapOf(
                "ok" to false,
                "reason" to "手机的音频播放器放不出这段语音",
                "detail" to (detail + " | mediaplayer: " + describeError(e)),
            )
        }
    }

    /** 异常转一行技术描述（只进「朗读诊断」，不给用户看）。 */
    private fun describeError(e: Throwable): String {
        val msg = e.message ?: ""
        return e.javaClass.simpleName + (if (msg.isBlank()) "" else ": " + msg)
    }

    /**
     * AudioTrack 直接播 PCM16。返回 null 表示这段 wav 的头部不是我们能直接喂的格式
     * （不是 PCM16 / 声道或采样率不支持），交给 MediaPlayer 兜底。
     */
    private fun playWithAudioTrack(file: File, id: String, seq: Int): AudioTrack? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        val head = ByteArray(44)
        file.inputStream().use { ins ->
            var read = 0
            while (read < head.size) {
                val n = ins.read(head, read, head.size - read)
                if (n <= 0) return null
                read += n
            }
        }
        if (String(head, 0, 4, Charsets.US_ASCII) != "RIFF") return null
        if (String(head, 8, 4, Charsets.US_ASCII) != "WAVE") return null
        val bb = ByteBuffer.wrap(head).order(ByteOrder.LITTLE_ENDIAN)
        val channels = bb.getShort(22).toInt()
        val sampleRate = bb.getInt(24)
        val bits = bb.getShort(34).toInt()
        if (channels != 1 && channels != 2) return null
        if (sampleRate < 8000 || sampleRate > 96000) return null
        if (bits != 16) return null
        val pcmLen = (file.length() - 44L).toInt()
        if (pcmLen <= 0) return null
        val pcm = ByteArray(pcmLen)
        RandomAccessFile(file, "r").use { raf ->
            raf.seek(44L)
            raf.readFully(pcm)
        }
        val mask = if (channels == 2) AudioFormat.CHANNEL_OUT_STEREO else AudioFormat.CHANNEL_OUT_MONO
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(sampleRate)
            .setChannelMask(mask)
            .build()
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            .setAudioFormat(format)
            .setBufferSizeInBytes(pcm.size)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build()
        if (track.state != AudioTrack.STATE_INITIALIZED) {
            try {
                track.release()
            } catch (_: Exception) {
            }
            return null
        }
        val wrote = track.write(pcm, 0, pcm.size)
        if (wrote <= 0) {
            try {
                track.release()
            } catch (_: Exception) {
            }
            return null
        }
        track.play()
        // MODE_STATIC 没有「播完」回调，按已播帧数轮询；seq 变了（stop/换句）就退出。
        val frames = if (channels == 2) pcm.size / 4 else pcm.size / 2
        val watcher = Thread {
            try {
                while (seq == sherpaPlaySeq) {
                    if (track.playbackHeadPosition >= frames) {
                        runOnUiThread {
                            if (seq == sherpaPlaySeq) sherpaAudio?.invokeMethod("done", id)
                        }
                        return@Thread
                    }
                    Thread.sleep(60L)
                }
            } catch (_: Throwable) {
            }
        }
        watcher.isDaemon = true
        watcher.start()
        return track
    }

    /** 兜底：交给系统 media 框架解 WAV。异步的 onError 也要如实上报（D286 口径）。 */
    private fun playWithMediaPlayer(file: File, id: String, seq: Int) {
        val player = MediaPlayer()
        player.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
        player.setDataSource(file.absolutePath)
        player.setOnCompletionListener {
            runOnUiThread { if (seq == sherpaPlaySeq) sherpaAudio?.invokeMethod("done", id) }
        }
        player.setOnErrorListener { _, _, _ ->
            runOnUiThread {
                if (seq == sherpaPlaySeq) {
                    sherpaAudio?.invokeMethod(
                        "failed",
                        mapOf(
                            "id" to id,
                            "reason" to "手机的音频播放器放不出这段语音",
                            "detail" to "mediaplayer onError",
                        ),
                    )
                }
            }
            true
        }
        player.prepare()
        player.start()
        sherpaPlayer = player
    }

    /** 暂停本地语音包播放（保留当前句的播放进度，继续时接着放）。 */
    private fun pauseSherpaAudio(): Boolean {
        var paused = false
        val track = sherpaTrack
        if (track != null) {
            try {
                if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                    track.pause()
                    paused = true
                }
            } catch (_: Exception) {
            }
        }
        val p = sherpaPlayer
        if (p != null) {
            try {
                if (p.isPlaying) {
                    p.pause()
                    paused = true
                }
            } catch (_: Exception) {
            }
        }
        return paused
    }

    /** 继续播放刚才暂停的本地语音包音频。 */
    private fun resumeSherpaAudio(): Boolean {
        var resumed = false
        val track = sherpaTrack
        if (track != null) {
            try {
                if (track.playState == AudioTrack.PLAYSTATE_PAUSED) {
                    track.play()
                    resumed = true
                }
            } catch (_: Exception) {
            }
        }
        val p = sherpaPlayer
        if (p != null) {
            try {
                if (!p.isPlaying) {
                    p.start()
                    resumed = true
                }
            } catch (_: Exception) {
            }
        }
        return resumed
    }

    private fun stopSherpaAudio() {
        sherpaPlaySeq++ // 让还在等「播完了」的回调/线程作废
        val track = sherpaTrack
        sherpaTrack = null
        if (track != null) {
            try {
                track.pause()
            } catch (_: Exception) {
            }
            try {
                track.flush()
            } catch (_: Exception) {
            }
            try {
                track.stop()
            } catch (_: Exception) {
            }
            try {
                track.release()
            } catch (_: Exception) {
            }
        }
        val p = sherpaPlayer
        sherpaPlayer = null
        if (p != null) {
            try {
                p.stop()
            } catch (_: Exception) {
            }
            try {
                p.release()
            } catch (_: Exception) {
            }
        }
    }

    /**
     * 用 FileProvider 把缓存里的 APK 转成 content:// 再交给系统安装器。
     *
     * 三个易错点：
     *  · Android 7+ 直接给 file:// 会抛 FileUriExposedException —— 必须走 provider；
     *  · 必须带 FLAG_GRANT_READ_URI_PERMISSION，否则安装器读不到文件；
     *  · Android 8+ 还要 REQUEST_INSTALL_PACKAGES 权限 + 用户允许「安装未知应用」，
     *    缺权限时系统会抛 ActivityNotFoundException，这里兜住返回 false。
     */
    private fun installApk(path: String): Boolean {
        if (path.isBlank()) return false
        return try {
            val file = File(path)
            if (!file.exists() || file.length() == 0L) return false
            val uri: Uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun statusMap(): Map<String, Any?> = mapOf(
        "ready" to ready,
        "chinese" to chinese,
        "engine" to tts?.engines?.firstOrNull()?.name,
        "voice" to voiceName,
        // 诊断用：引擎一共报了几个语音、其中几个被当成中文列出来。
        // 「语音包为 0」到底是引擎没装、还是装了但没认出来，靠这两个数分开。
        "total" to (tts?.voices?.size ?: 0),
        "listed" to voiceList().size,
    )

    /** 本机已装的中文语音包（引擎未就绪时返回空表，UI 自行提示）。 */
    private fun voiceList(): List<Map<String, Any?>> {
        val engine = tts ?: return emptyList()
        return try {
            engine.voices
                ?.filter { v ->
                    // 有的引擎把中文报成 und / zh-Hans / zh-Hant，只认 zh|cmn|yue 会整张表空掉
                    // （用户就会觉得「APP 里一个语音包都没有」）。这里放宽到语言标签包含中文。
                    val tag = v.locale.toLanguageTag().lowercase()
                    val lang = v.locale.language.lowercase()
                    lang == "zh" || lang == "cmn" || lang == "yue" ||
                        tag.startsWith("zh") || tag.contains("-cn") ||
                        tag.contains("hans") || tag.contains("hant")
                }
                ?.map { v ->
                    // 中文引擎的语音名通常是 zh-cn-x-ccc-local / cmn-cn-x-ccc-local 这类内部名，
                    // 直接展示对用户没意义；label 只给语言 + 性别线索（引擎不给性别，就别编）。
                    mapOf(
                        "name" to v.name,
                        "locale" to v.locale.toLanguageTag(),
                        "label" to v.locale.displayName,
                        "quality" to v.quality,
                        "network" to v.isNetworkConnectionRequired,
                        // 引擎不提供性别时给 null，UI 显示「未知」——不猜、不编
                        "gender" to genderOf(v),  // 已是 null 或 male/female
                    )
                }
                ?.sortedWith(compareBy({ it["network"] == true }, { "${it["name"]}" }))
                ?: emptyList()
        } catch (_: Exception) {
            emptyList()
        }
    }

    // ---------------- 语音性别标签（能查就标，查不到就「未知」，绝不按名字猜） ----------------
    //
    // 用户实报「APP 没有男声」：安卓只报一个 locale 显示名（都叫「中文」），
    // 实际可能有男女两套音色，界面上看起来就像只有一个。
    // Voice.getFeatures()（API 21+ 公开接口）在 Google 引擎里带 "gender=female|male"，
    // 有就标出来；国产引擎大多不给，就标「未知」，并由 App 侧用音调语速做近似。

    private val genderCache = HashMap<String, String>()

    private fun genderOf(voice: android.speech.tts.Voice): String? {
        val cached = genderCache[voice.name]
        if (cached != null) return cached.ifEmpty { null }
        val parsed = parseGender(voice)
        genderCache[voice.name] = parsed
        return parsed.ifEmpty { null }
    }

    /** 从 Voice.features 里取性别；取不到返回空串（= 引擎不提供）。 */
    private fun parseGender(voice: android.speech.tts.Voice): String {
        val features = try {
            voice.features
        } catch (_: Exception) {
            null
        } ?: return ""
        for (f in features) {
            val low = f.lowercase()
            if (!low.startsWith("gender")) continue
            val v = low.substringAfter("=", "").trim()
            if (v.startsWith("f")) return "female"
            if (v.startsWith("m")) return "male"
        }
        return ""
    }

    /** 切换语音包：空串 = 恢复引擎默认（setVoice(null)）。 */
    private fun applyVoice(name: String): Boolean {
        val engine = tts ?: return false
        return try {
            if (name.isBlank()) {
                engine.setVoice(null)
                true
            } else {
                val target = engine.voices?.firstOrNull { it.name == name } ?: return false
                engine.setVoice(target) == TextToSpeech.SUCCESS
            }
        } catch (_: Exception) {
            false
        }
    }

    /**
     * 引擎实际音色是否已经不是我们设的那个。
     *
     * 为什么需要判断而不是无脑重设：`setVoice` 落在朗读中途就是突兀的「变声」，
     * 所以只在**确实漂移了**（被通知声/来电打断、引擎重置）时才设，且只在段界设。
     */
    private fun voiceDrifted(): Boolean {
        val want = voiceName ?: return false
        val cur = try {
            tts?.voice?.name
        } catch (_: Exception) {
            null
        }
        return cur != want
    }

    /** 段界守护：音色掉了就补回来（没掉是空操作）。 */
    private fun ensureVoice() {
        if (!ready || voiceName == null) return
        if (!voiceDrifted()) return
        applyVoice(voiceName ?: "")
    }

    /**
     * 被外部打断后从断点续播。
     *
     * [stopMs] 之后如果又有分段开始念（lastStartMs 更新），说明引擎自己恢复过，
     * 不再补播——否则会和引擎的续播叠成两路声音。
     */
    private fun resumeAfterInterruption(expectedId: String, stopMs: Long, seq: Int) {
        val id = expectedId.substringBeforeLast('#')
        val chunks = speakingChunks
        if (chunks.isEmpty()) return
        val from = speakingIndex.coerceIn(0, chunks.size - 1)
        val remaining = chunks.drop(from).joinToString("")
        if (remaining.isBlank()) return
        Handler(Looper.getMainLooper()).postDelayed({
            if (speakSeq != seq) return@postDelayed
            if (lastUtteranceId != expectedId) return@postDelayed
            if (lastStartMs >= stopMs) return@postDelayed
            // 通知声往往只占一两秒，等它过去再开口，免得刚念又被压掉。
            speakNow(remaining, id, currentRate)
        }, interruptionResumeDelayMs)
    }

    /** 惰性初始化；已就绪则立即回调。 */
    private fun ensureTts(onReady: () -> Unit) {
        if (ready) {
            onReady()
            return
        }
        if (tts != null) {
            // 初始化进行中：稍后再报状态（Dart 侧按钮已可见，多一次查询无副作用）
            onReady()
            return
        }
        tts = TextToSpeech(applicationContext) { status ->
            if (status == TextToSpeech.SUCCESS) {
                val engine = tts
                val zh = try {
                    val r = engine?.setLanguage(Locale.SIMPLIFIED_CHINESE)
                    r != TextToSpeech.LANG_MISSING_DATA && r != TextToSpeech.LANG_NOT_SUPPORTED
                } catch (_: Exception) {
                    false
                }
                chinese = zh
                if (!zh) {
                    // 没有中文语音包时退回系统默认语言，至少不会静音
                    try {
                        engine?.setLanguage(Locale.getDefault())
                    } catch (_: Exception) {
                    }
                }
                try {
                    engine?.setSpeechRate(1.0f)
                } catch (_: Exception) {
                }
                engine?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) {
                        // 记下正在念第几段：暂停时据此算出剩余原文。
                        val idx = utteranceId?.substringAfterLast('#', "")?.toIntOrNull()
                        if (idx != null) speakingIndex = idx
                        lastStartMs = SystemClock.uptimeMillis()
                        // 引擎真的开口了：告诉 Dart，好收掉「接了任务却没开口」的看门狗。
                        // 以前只有 done / failed 两种回报，引擎静默丢任务时 Dart 侧
                        // 完全看不出「一句都没念」，界面只能一直亮着图标（D286）。
                        if (idx == 0 && utteranceId != null) {
                            val taskId = utteranceId.substringBeforeLast('#')
                            runOnUiThread { channel?.invokeMethod("started", taskId) }
                        }
                        // 段界把音色补回来：一页是「多段排队」播的，通知声打断后
                        // 引擎可能把音色丢回默认，剩下的段就全用默认音念完（听感=变声）。
                        // 这里在**每段开口前**检查，只有真丢了才重设，不在朗读中途切音。
                        ensureVoice()
                    }

                    override fun onDone(utteranceId: String?) {
                        // 只有「最后一段」播完才通知 Dart，避免逐段熄灭/重亮。
                        // 单段朗读的 id 就是 `...#0`，用完整 id 比对可以一并覆盖。
                        // 分批投喂：这一批念完了、后面还有，就续投下一批（D286）。
                        if (continueQueue(utteranceId)) return
                        val expected = lastUtteranceId ?: return
                        if (utteranceId != expected) return
                        lastUtteranceId = null
                        notifyDone(expected)
                    }

                    /**
                     * 引擎把队列停了。`interrupted` 为 true 才是**外部打断**
                     * （通知声/来电抢走音频焦点），我们自己的 stop() 走 false。
                     *
                     * 外部打断后引擎不会自己接着念，onDone 也不会来 → Dart 侧那一页
                     * 既没声音也没回调，只能等看门狗（最短 20 秒）才翻页，用户听到的是
                     * 「念到一半突然没声了」。所以这里恢复音色后从断点续播一次；
                     * 若打断之后引擎其实自己接着念了（lastStartMs 更新过），就不补，避免重念。
                     */
                    override fun onStop(utteranceId: String?, interrupted: Boolean) {
                        if (!interrupted) return
                        val expected = lastUtteranceId ?: return
                        if (utteranceId == null) return
                        if (utteranceId.substringBeforeLast('#') != expected.substringBeforeLast('#')) return
                        resumeAfterInterruption(expected, SystemClock.uptimeMillis(), speakSeq)
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) {
                        notifyFailed(utteranceId)
                    }

                    override fun onError(utteranceId: String?, errorCode: Int) {
                        notifyFailed(utteranceId)
                    }
                })
                ready = true
            }
            onReady()
        }
    }

    /**
     * 告诉 Dart「这条朗读任务结束了」。
     *
     * 必须回主线程：UtteranceProgressListener 的回调跑在引擎的 binder 线程，
     * 而 MethodChannel.invokeMethod 要求在主线程调用。
     */
    private fun notifyDone(utteranceId: String) {
        val id = utteranceId.substringBeforeLast('#')
        runOnUiThread { channel?.invokeMethod("done", id) }
    }

    /**
     * 引擎报错：只有错在「当前这条任务」上才收尾，别让上一条的残余错误把新的一页掐掉。
     *
     * 必须如实回 `failed`：以前这里回的是 done（当成「念完了」），于是引擎念不出来的
     * 那一段表现为「图标熄灭、一句没听到、也没有任何提示」，用户只能报「不能发音」（D286）。
     */
    private fun notifyFailed(utteranceId: String?) {
        val expected = lastUtteranceId ?: return
        if (utteranceId == null) return
        if (utteranceId.substringBeforeLast('#') != expected.substringBeforeLast('#')) return
        lastUtteranceId = null
        val id = expected.substringBeforeLast('#')
        runOnUiThread {
            channel?.invokeMethod(
                "failed",
                mapOf(
                    "id" to id,
                    "message" to "手机朗读引擎念不出这段文字（可能含它不认识的字或符号）",
                ),
            )
        }
    }

    private fun speakNow(text: String, id: String, rate: Float): Boolean {
        val engine = tts ?: return false
        return try {
            speakSeq++
            // 先清「等哪一段」：engine.stop() 之后可能还有迟到的 onDone / onError，
            // 不清会让它去通知一个已经被停掉的旧任务，把连续朗读错接回去。
            lastUtteranceId = null
            engine.stop()
            clearPaused()
            currentRate = if (rate <= 0f) 1.0f else rate
            engine.setSpeechRate(currentRate)
            // 音调范围 [0.5, 2.0]；越界会被引擎静默忽略，这里夹一下更保险
            engine.setPitch(pitch.coerceIn(0.5f, 2.0f))
            // 每次开念前重新应用语音包：通知声等打断会触发音频焦点丢失，
            // 部分系统 TTS 引擎会丢掉 setVoice 的状态，下一页就念回默认音色，
            // 表现为「连续朗读时声音突然变了」。重新设一次保证音色不变。
            applyVoice(voiceName ?: "")
            val chunks = splitForTts(text)
            if (chunks.isEmpty()) {
                lastUtteranceId = null
                speakingChunks = emptyList()
                speakingIndex = 0
                return false
            }
            speakingChunks = chunks
            speakingIndex = 0
            queueNext = 0
            lastUtteranceId = "$id#${chunks.size - 1}"
            val params = Bundle()
            if (!enqueueBatch(engine, id, params)) {
                lastUtteranceId = null
                speakingChunks = emptyList()
                speakingIndex = 0
                queueNext = 0
                runOnUiThread {
                    channel?.invokeMethod(
                        "failed",
                        mapOf(
                            "id" to id,
                            "message" to "手机朗读引擎拒绝朗读这段文字（可能没装中文语音包）",
                        ),
                    )
                }
                return false
            }
            true
        } catch (e: Exception) {
            lastUtteranceId = null
            false
        }
    }

    /**
     * 投一批分段给引擎（D286）。
     *
     * 一次投几十段时，个别引擎/机型会把超出队列容量的分段悄悄丢掉：`speak()` 返回成功，
     * 却既不 onStart 也不 onError，用户看到的就是「喇叭一直亮着、一点声音都没有」。
     * 这里一次只投 [ttsBatchSize] 段，本批最后一段念完（onDone）再投下一批，
     * 队列永远是短的，念起来不会断。
     *
     * @return 本批是否至少有一段被引擎接下（false = 引擎拒读，调用方按失败上报）
     */
    private fun enqueueBatch(
        engine: android.speech.tts.TextToSpeech,
        id: String,
        params: Bundle
    ): Boolean {
        val chunks = speakingChunks
        if (queueNext >= chunks.size) return false
        val from = queueNext
        val to = minOf(chunks.size, from + ttsBatchSize)
        queueNext = to
        batchLastAccepted = -1
        var accepted = 0
        for (i in from until to) {
            // 只有整段朗读的第一段 flush 掉旧队列，后面一律排队（分批也一样）
            val mode = if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
            // 引擎可能直接拒读（语种不支持 / 字符集不支持 / 语音数据没下完）：
            // 返回 ERROR 时一句都不会出声，必须让 Dart 侧知道原因，
            // 否则用户看到的就是「喇叭亮了又灭、没声音」（D285）。
            if (engine.speak(chunks[i], mode, params, "$id#$i") != TextToSpeech.ERROR) {
                accepted++
                batchLastAccepted = i
            }
        }
        return accepted > 0
    }

    /**
     * 本批最后一段念完时续投下一批；没有下一批（或已被停止）就返回 false，
     * 交给 onDone 按「整页念完」收尾。
     */
    private fun continueQueue(utteranceId: String?): Boolean {
        if (utteranceId == null) return false
        if (lastUtteranceId == null) return false
        if (speakingChunks.isEmpty()) return false
        if (queueNext >= speakingChunks.size) return false
        if (batchLastAccepted < 0) return false
        val idx = utteranceId.substringAfterLast('#', "").toIntOrNull() ?: return false
        if (idx != batchLastAccepted) return false
        val engine = tts ?: return false
        val taskId = utteranceId.substringBeforeLast('#')
        return enqueueBatch(engine, taskId, Bundle())
    }

    /** 清掉暂停存档（新开一段朗读 / 停止 / 已续播后调用）。 */
    private fun clearPaused() {
        pausedText = null
        pausedId = null
    }

    /**
     * 按句读切段。
     *
     * 上限 200 字（远低于引擎 4000 字上限）是**为了暂停精度**：安卓引擎只能
     * 整段停，段越细，「继续朗读」就从越靠近暂停点的地方接上；段界一律落在
     * 句读处（。！？；换行），所以听起来仍是自然停顿，不会在句子中间断开。
     */
    private fun splitForTts(text: String): List<String> {
        val max = 800
        if (text.length <= max) return listOf(text)
        val out = ArrayList<String>()
        val sb = StringBuilder()
        for (ch in text) {
            sb.append(ch)
            val boundary = ch == '。' || ch == '！' || ch == '？' || ch == '；' || ch == '\n'
            if (sb.length >= max || (boundary && sb.length >= max / 3)) {
                out.add(sb.toString())
                sb.setLength(0)
            }
        }
        if (sb.isNotEmpty()) out.add(sb.toString())
        return out
    }

    /**
     * 连续朗读的「后台保活」开关（D295）。
     *
     * 只让 Dart 侧不喊停（ttsBackgroundKeepAlive）在真机上不够：App 退到后台后
     * 会被系统当缓存进程冻结，息屏后 CPU 还会进休眠；而朗读靠本进程里的回调
     * 一段段接力（系统引擎念完回 done 才接下一批/下一页，本地语音包每句播完
     * 才播下一句），进程一停就断在当前这句/页。
     * 这里在连读期间起 mediaPlayback 前台服务（进程保持前台）+ 拿
     * PARTIAL_WAKE_LOCK（息屏也不睡），停读就收掉。置 true 时 App 一定在前台
     * （用户刚点下连读），不碰 Android 12+「后台不许启动前台服务」的限制。
     */
    private fun setReadingKeepAlive(on: Boolean) {
        try {
            val intent = Intent(this, ReadingKeepAliveService::class.java)
            if (on) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(intent)
                } else {
                    startService(intent)
                }
            } else {
                stopService(intent)
            }
        } catch (e: Throwable) {
            // 个别 ROM/时机系统拒绝启动：退回「没有保活」，别把朗读本身弄崩
            Log.w("xxmz", "reading keepAlive=$on failed: $e")
        }
    }

    override fun onDestroy() {
        try {
            stopService(Intent(this, ReadingKeepAliveService::class.java))
        } catch (_: Throwable) {
        }
        try {
            tts?.stop()
            tts?.shutdown()
        } catch (_: Exception) {
        }
        tts = null
        // 本地语音包播放器：不 release 会泄漏播放器（App 退出后仍占音频焦点）
        stopSherpaAudio()
        sherpaAudio = null
        super.onDestroy()
    }
}

/**
 * 连续朗读的后台保活前台服务（D295）。
 *
 * 为什么非要前台服务 + WakeLock：
 *  · Android 8+ 的普通后台服务随时会被系统掐掉；Android 11+ 还会把退到后台的
 *    应用进程当缓存进程冻结，Dart 的定时器与每句播完的回调都不再跑——
 *    表现出来就是「一切后台/息屏，念完这一句（或这一页）就没声了」；
 *  · 前台服务（mediaPlayback 类型）让进程保持前台优先级，PARTIAL_WAKE_LOCK
 *    让息屏时 CPU 不休眠，朗读才能一页接一页地念下去。
 * 通知必须完全静音：提示音会抢音频焦点，反倒把正在念的朗读打断。
 */
class ReadingKeepAliveService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForegroundCompat()
        acquireWakeLock()
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // 从最近任务里划掉应用：本来就不该再念了，不留下常驻通知
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        releaseWakeLock()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {
        }
        super.onDestroy()
    }

    private fun startForegroundCompat() {
        val channelId = KEEPALIVE_CHANNEL
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            if (nm != null && nm.getNotificationChannel(channelId) == null) {
                val ch = NotificationChannel(
                    channelId,
                    "连续朗读",
                    NotificationManager.IMPORTANCE_LOW
                )
                ch.setSound(null, null)
                ch.enableVibration(false)
                ch.setShowBadge(false)
                nm.createNotificationChannel(ch)
            }
        }
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pi = PendingIntent.getActivity(
            this,
            0,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif: Notification = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("连续朗读中")
            .setContentText("正在朗读原文，点此回到应用")
            .setContentIntent(pi)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                KEEPALIVE_NOTIF_ID,
                notif,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(KEEPALIVE_NOTIF_ID, notif)
        }
    }

    private fun acquireWakeLock() {
        try {
            val held = wakeLock
            if (held != null && held.isHeld) return
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            val wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "xxmz:reading_keepalive")
            wl.setReferenceCounted(false)
            wl.acquire()
            wakeLock = wl
        } catch (e: Throwable) {
            Log.w("xxmz", "acquire wakeLock failed: $e")
        }
    }

    private fun releaseWakeLock() {
        try {
            val wl = wakeLock
            wakeLock = null
            if (wl != null && wl.isHeld) wl.release()
        } catch (_: Throwable) {
        }
    }

    companion object {
        private const val KEEPALIVE_CHANNEL = "xxmz_reading_keepalive"
        private const val KEEPALIVE_NOTIF_ID = 4713
    }
}
