package cloud.zerk.play

import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.text.DefaultSubtitleParserFactory
import androidx.media3.extractor.text.SubtitleParser
import cloud.zerk.play.mkv.EbmlProcessor
import cloud.zerk.play.mkv.MatroskaExtractor
import io.github.peerless2012.ass.media.AssHandler
import io.github.peerless2012.ass.media.parser.AssSubtitleParserFactory
import java.util.regex.Pattern

@OptIn(UnstableApi::class)
class ZerkAssParserFactory(private val handler: AssHandler) : SubtitleParser.Factory {
    private val ass = AssSubtitleParserFactory(handler)
    private val plain = DefaultSubtitleParserFactory()

    override fun supportsFormat(format: Format) = plain.supportsFormat(format)

    override fun getCueReplacementBehavior(format: Format) = plain.getCueReplacementBehavior(format)

    override fun create(format: Format): SubtitleParser {
        if (format.sampleMimeType != MimeTypes.TEXT_SSA) return plain.create(format)
        return try {
            ass.create(format)
        } catch (e: Throwable) {
            Log.e("ZerkAss", "libass track failed, using text rendering", e)
            plain.create(format)
        }
    }
}

@OptIn(UnstableApi::class)
class ZerkAssMatroskaExtractor(
    subtitleParserFactory: SubtitleParser.Factory, flags: Int, private val handler: AssHandler,
) : MatroskaExtractor(subtitleParserFactory, flags) {
    private var attachmentName: String? = null
    private var attachmentMime: String? = null
    private var attachmentData: ByteArray? = null

    override fun getElementType(id: Int): Int = when (id) {
        ID_ATTACHMENTS, ID_ATTACHED_FILE -> EbmlProcessor.ELEMENT_TYPE_MASTER
        ID_FILE_NAME, ID_FILE_MIME_TYPE -> EbmlProcessor.ELEMENT_TYPE_STRING
        ID_FILE_DATA -> EbmlProcessor.ELEMENT_TYPE_BINARY
        else -> super.getElementType(id)
    }

    override fun isLevel1Element(id: Int) = super.isLevel1Element(id) || id == ID_ATTACHMENTS

    override fun startMasterElement(id: Int, contentPosition: Long, contentSize: Long) {
        when (id) {
            ID_EBML -> {
                val current = extractorOutput
                if (current != null && current !is AssOutput) extractorOutput = AssOutput(current, handler, this)
                super.startMasterElement(id, contentPosition, contentSize)
            }
            ID_ATTACHED_FILE -> clearAttachment()
            else -> super.startMasterElement(id, contentPosition, contentSize)
        }
    }

    override fun endMasterElement(id: Int) {
        when (id) {
            ID_VIDEO -> {
                val track = getCurrentTrack(id)
                handler.setVideoSize(track.width, track.height)
                super.endMasterElement(id)
            }
            ID_ATTACHED_FILE -> {
                val name = attachmentName
                val mime = attachmentMime
                val data = attachmentData
                if (name != null && mime != null && data != null &&
                    (mime in FONT_MIME_TYPES || (mime == "application/octet-stream" && FONT_EXTENSIONS.any { name.lowercase().endsWith(it) }))
                ) handler.addFont(name, data)
                clearAttachment()
            }
            else -> super.endMasterElement(id)
        }
    }

    override fun stringElement(id: Int, value: String) {
        when (id) {
            ID_FILE_NAME -> attachmentName = value
            ID_FILE_MIME_TYPE -> attachmentMime = value
            else -> super.stringElement(id, value)
        }
    }

    override fun binaryElement(id: Int, contentSize: Int, input: ExtractorInput) {
        if (id == ID_FILE_DATA) {
            val data = ByteArray(contentSize)
            input.readFully(data, 0, contentSize)
            attachmentData = data
        } else {
            super.binaryElement(id, contentSize, input)
        }
    }

    private fun clearAttachment() {
        attachmentName = null
        attachmentMime = null
        attachmentData = null
    }

    fun sample() = subtitleSample

    private class AssOutput(
        private val delegate: ExtractorOutput, private val handler: AssHandler, private val extractor: ZerkAssMatroskaExtractor,
    ) : ExtractorOutput by delegate {
        override fun track(id: Int, type: Int): TrackOutput {
            val output = delegate.track(id, type)
            return if (type == C.TRACK_TYPE_TEXT) AssTrack(output, handler, extractor) else output
        }
    }

    private class AssTrack(
        private val delegate: TrackOutput, private val handler: AssHandler, private val extractor: ZerkAssMatroskaExtractor,
    ) : TrackOutput by delegate {
        private var isAss = false
        private var trackId: String? = null

        override fun format(format: Format) {
            if (format.sampleMimeType == MimeTypes.TEXT_SSA || format.codecs == MimeTypes.TEXT_SSA) {
                isAss = true
                trackId = format.id
            }
            delegate.format(format)
        }

        override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
            if (isAss && timeUs != C.TIME_UNSET) {
                val sample = extractor.sample()
                val endIndex = tokenIndex(sample.data, 1)
                val lineIndex = tokenIndex(sample.data, 2)
                val durationUs = timecodeUs(sample.data.decodeToString(endIndex, lineIndex - 1))
                handler.readTrackDialogue(trackId, timeUs / 1000, durationUs / 1000, sample.data, lineIndex, sample.limit() - lineIndex)
            }
            delegate.sampleMetadata(timeUs, flags, size, offset, cryptoData)
        }

        private fun timecodeUs(text: String): Long {
            val m = TIMECODE.matcher(text.trim { it <= ' ' })
            if (!m.matches()) return C.TIME_UNSET
            return (m.group(1)?.toLong() ?: 0L) * 3600 * C.MICROS_PER_SECOND + m.group(2)!!.toLong() * 60 * C.MICROS_PER_SECOND +
                m.group(3)!!.toLong() * C.MICROS_PER_SECOND + m.group(4)!!.toLong() * 10000
        }

        private fun tokenIndex(array: ByteArray, token: Int): Int {
            var found = 0
            array.forEachIndexed { index, byte ->
                if (byte == COMMA && ++found == token) return index + 1
            }
            return 0
        }
    }

    private companion object {
        const val ID_EBML = 0x1A45DFA3
        const val ID_VIDEO = 0xE0
        const val ID_ATTACHMENTS = 0x1941A469
        const val ID_ATTACHED_FILE = 0x61A7
        const val ID_FILE_NAME = 0x466E
        const val ID_FILE_MIME_TYPE = 0x4660
        const val ID_FILE_DATA = 0x465C
        const val COMMA = ','.code.toByte()
        val TIMECODE: Pattern = Pattern.compile("""(?:(\d+):)?(\d+):(\d+)[:.](\d+)""")
        val FONT_MIME_TYPES = setOf(
            "font/collection", "font/ttf", "font/otf", "font/sfnt", "font/woff", "font/woff2", "application/font-sfnt",
            "application/font-woff", "application/x-truetype-font", "application/vnd.ms-opentype", "application/x-font",
            "application/x-font-ttf", "application/x-font-otf",
        )
        val FONT_EXTENSIONS = listOf(".ttf", ".otf", ".ttc", ".otc")
    }
}
