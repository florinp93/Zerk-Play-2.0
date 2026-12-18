package cloud.zerk.play

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@OptIn(UnstableApi::class)
@RunWith(AndroidJUnit4::class)
class MatroskaPlaybackTest {
    @Test
    fun playsFileWithTracksAfterClusters() = play("tail_tracks.mkv")

    @Test
    fun playsNormalFile() = play("normal.mkv")

    private fun play(name: String) {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val done = CountDownLatch(1)
        var player: ExoPlayer? = null
        var tracks: Tracks? = null
        var error: PlaybackException? = null
        var seeked = false
        var positionAfterSeek = C.TIME_UNSET
        instrumentation.runOnMainSync {
            val context = instrumentation.context
            val exo = ExoPlayer.Builder(context)
                .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context), ZerkExtractors()))
                .build()
            exo.addListener(object : Player.Listener {
                override fun onPlaybackStateChanged(state: Int) {
                    if (state != Player.STATE_READY) return
                    if (!seeked) {
                        tracks = exo.currentTracks
                        seeked = true
                        exo.seekTo(12_000)
                    } else if (positionAfterSeek == C.TIME_UNSET) {
                        positionAfterSeek = exo.currentPosition
                        done.countDown()
                    }
                }

                override fun onPlayerError(e: PlaybackException) {
                    error = e
                    done.countDown()
                }
            })
            exo.setMediaItem(MediaItem.fromUri("asset:///mkv/$name"))
            exo.prepare()
            exo.play()
            player = exo
        }
        val finished = done.await(30, TimeUnit.SECONDS)
        instrumentation.runOnMainSync { player?.release() }
        assertTrue("timed out", finished)
        assertNull(error)
        val groups = tracks!!.groups
        for (type in listOf(C.TRACK_TYPE_VIDEO, C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_TEXT)) {
            assertEquals("$name type $type", 1, groups.count { it.type == type })
        }
        assertTrue(groups.single { it.type == C.TRACK_TYPE_VIDEO }.isSupported)
        assertTrue(groups.single { it.type == C.TRACK_TYPE_AUDIO }.isSupported)
        assertTrue("position $positionAfterSeek", positionAfterSeek in 10_000..13_000)
    }
}
