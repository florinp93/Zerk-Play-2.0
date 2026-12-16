package cloud.zerk.play

import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.net.Socket
import java.security.KeyStore
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLEngine
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509ExtendedTrustManager
import javax.net.ssl.X509TrustManager

object TlsTrust {
    @Volatile private var insecure = false
    @Volatile private var extra: List<X509Certificate> = emptyList()
    private var installed = false

    private val system: X509TrustManager by lazy {
        val factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
        factory.init(null as KeyStore?)
        factory.trustManagers.filterIsInstance<X509TrustManager>().first()
    }

    fun install(messenger: BinaryMessenger) {
        MethodChannel(messenger, "zerk/tls").setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    insecure = call.argument<Boolean>("insecure") == true
                    extra = call.argument<List<String>>("pems").orEmpty().mapNotNull { ChainCheck.parse(it.toByteArray()) }
                    apply()
                    result.success(null)
                }
                "verify" -> {
                    val leaf = ChainCheck.parse(call.argument<ByteArray>("leaf"))
                    val intermediate = ChainCheck.parse(call.argument<String>("intermediate")?.toByteArray())
                    val host = call.argument<String>("host").orEmpty()
                    result.success(leaf != null && intermediate != null && ChainCheck.verify(system, leaf, intermediate, host))
                }
                else -> result.notImplemented()
            }
        }
    }

    @Synchronized
    private fun apply() {
        if (installed || (!insecure && extra.isEmpty())) return
        val context = SSLContext.getInstance("TLS")
        context.init(null, arrayOf(Repairing(system)), null)
        val verifier: HostnameVerifier = HttpsURLConnection.getDefaultHostnameVerifier()
        HttpsURLConnection.setDefaultSSLSocketFactory(context.socketFactory)
        HttpsURLConnection.setDefaultHostnameVerifier { host, session -> insecure || verifier.verify(host, session) }
        installed = true
    }

    private class Repairing(private val base: X509TrustManager) : X509ExtendedTrustManager() {
        private val extended = base as? X509ExtendedTrustManager

        private inline fun check(chain: Array<X509Certificate>, verify: (Array<X509Certificate>) -> Unit) {
            if (insecure) return
            try {
                verify(chain)
            } catch (e: CertificateException) {
                verify(ChainCheck.complete(chain, extra) ?: throw e)
            }
        }

        override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) =
            check(chain) { base.checkServerTrusted(it, authType) }

        override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String, socket: Socket?) =
            check(chain) { if (extended != null) extended.checkServerTrusted(it, authType, socket) else base.checkServerTrusted(it, authType) }

        override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String, engine: SSLEngine?) =
            check(chain) { if (extended != null) extended.checkServerTrusted(it, authType, engine) else base.checkServerTrusted(it, authType) }

        override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) =
            base.checkClientTrusted(chain, authType)

        override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String, socket: Socket?) =
            base.checkClientTrusted(chain, authType)

        override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String, engine: SSLEngine?) =
            base.checkClientTrusted(chain, authType)

        override fun getAcceptedIssuers(): Array<X509Certificate> = base.acceptedIssuers
    }
}
