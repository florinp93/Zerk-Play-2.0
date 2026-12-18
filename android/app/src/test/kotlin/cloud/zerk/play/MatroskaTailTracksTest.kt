package cloud.zerk.play

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.MimeTypes
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.text.DefaultSubtitleParserFactory
import androidx.media3.test.utils.FakeExtractorInput
import androidx.media3.test.utils.FakeExtractorOutput
import androidx.media3.test.utils.FakeTrackOutput
import cloud.zerk.play.mkv.MatroskaExtractor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MatroskaTailTracksTest {
    private fun bytes(name: String) = javaClass.classLoader!!.getResourceAsStream("mkv/$name")!!.use { it.readBytes() }

    private fun patched(): Extractor = MatroskaExtractor(DefaultSubtitleParserFactory(), 0)

    private fun stock(): Extractor = androidx.media3.extractor.mkv.MatroskaExtractor(DefaultSubtitleParserFactory(), 0)

    private class Run(val extractor: Extractor, data: ByteArray) {
        val output = FakeExtractorOutput()
        val input: FakeExtractorInput = FakeExtractorInput.Builder().setData(data).build()
        private val position = PositionHolder()
        var tracksAtEnd = -1

        init {
            extractor.init(output)
        }

        fun step(): Int {
            val result = extractor.read(input, position)
            if (result == Extractor.RESULT_SEEK) input.setPosition(position.position.toInt())
            if (tracksAtEnd < 0 && output.tracksEnded) tracksAtEnd = output.numberOfTracks
            return result
        }

        fun untilTracksEnded() {
            while (!output.tracksEnded && step() != Extractor.RESULT_END_OF_INPUT) Unit
        }

        fun toEnd() {
            while (step() != Extractor.RESULT_END_OF_INPUT) Unit
        }

        fun tracks(): List<FakeTrackOutput> = (0 until output.trackOutputs.size()).map { output.trackOutputs.valueAt(it) }

        fun track(type: Int) = tracks().single { MimeTypes.getTrackType(it.lastFormat!!.sampleMimeType) == type || (type == C.TRACK_TYPE_TEXT && it.lastFormat!!.sampleMimeType == MimeTypes.APPLICATION_MEDIA3_CUES) }
    }

    @Test
    fun stockExtractorEndsTracksEmptyWhenTracksFollowClusters() {
        val run = Run(stock(), bytes("tail_tracks.mkv"))
        run.untilTracksEnded()
        assertEquals(0, run.tracksAtEnd)
    }

    @Test
    fun readsTracksPlacedAfterClusters() {
        val run = Run(patched(), bytes("tail_tracks.mkv"))
        run.untilTracksEnded()
        assertEquals(3, run.tracksAtEnd)
        assertTrue(run.output.seekMap!!.isSeekable)
        run.toEnd()
        assertEquals(3, run.output.numberOfTracks)
        val reference = Run(stock(), bytes("normal.mkv")).apply { toEnd() }
        for (type in listOf(C.TRACK_TYPE_VIDEO, C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_TEXT)) {
            val got = run.track(type)
            val want = reference.track(type)
            assertEquals(want.sampleCount, got.sampleCount)
            assertEquals(want.lastFormat!!.sampleMimeType, got.lastFormat!!.sampleMimeType)
            assertEquals(want.getSampleTimeUs(0), got.getSampleTimeUs(0))
            assertEquals(want.getSampleTimeUs(want.sampleCount - 1), got.getSampleTimeUs(got.sampleCount - 1))
        }
        assertEquals("en", run.track(C.TRACK_TYPE_VIDEO).lastFormat!!.language)
    }

    @Test
    fun normalFileMatchesStockExtractor() {
        val got = Run(patched(), bytes("normal.mkv")).apply { untilTracksEnded() }
        assertEquals(3, got.tracksAtEnd)
        got.toEnd()
        val want = Run(stock(), bytes("normal.mkv")).apply { toEnd() }
        assertEquals(want.output.numberOfTracks, got.output.numberOfTracks)
        for (type in listOf(C.TRACK_TYPE_VIDEO, C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_TEXT)) {
            assertEquals(want.track(type).sampleCount, got.track(type).sampleCount)
            assertEquals(want.track(type).lastFormat, got.track(type).lastFormat)
        }
    }

    @Test
    fun seeksInBothLayouts() {
        for (name in listOf("normal.mkv", "tail_tracks.mkv")) {
            val run = Run(patched(), bytes(name))
            run.untilTracksEnded()
            val seekMap = run.output.seekMap!!
            assertTrue(name, seekMap.isSeekable)
            val targetUs = 12_000_000L
            val point = seekMap.getSeekPoints(targetUs).first
            assertTrue(name, point.timeUs in 1..targetUs)
            run.extractor.seek(point.position, targetUs)
            run.input.setPosition(point.position.toInt())
            run.tracks().forEach { it.clear() }
            run.toEnd()
            val video = run.track(C.TRACK_TYPE_VIDEO)
            assertTrue(name, video.sampleCount > 0)
            assertEquals(name, point.timeUs, video.getSampleTimeUs(0))
            assertTrue(name, video.getSampleFlags(0) and C.BUFFER_FLAG_KEY_FRAME != 0)
            assertEquals(name, 3, run.output.numberOfTracks)
        }
    }

    @Test
    fun factoryUsesPatchedExtractor() {
        val extractors = ZerkExtractors().createExtractors(Uri.parse("https://host/Videos/1/stream.mkv"), emptyMap())
        assertTrue(extractors.any { it is MatroskaExtractor })
        assertFalse(extractors.any { it is androidx.media3.extractor.mkv.MatroskaExtractor })
        assertTrue(ZerkExtractors().createExtractors().any { it is MatroskaExtractor })
    }
}
