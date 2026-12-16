package cloud.zerk.play

import java.io.ByteArrayInputStream
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import javax.net.ssl.X509TrustManager

object ChainCheck {
    fun parse(bytes: ByteArray?): X509Certificate? = bytes?.let {
        runCatching { CertificateFactory.getInstance("X.509").generateCertificate(ByteArrayInputStream(it)) as X509Certificate }
            .getOrNull()
    }

    fun authType(leaf: X509Certificate): String = if (leaf.publicKey.algorithm == "EC") "ECDHE_ECDSA" else "ECDHE_RSA"

    fun verify(base: X509TrustManager, leaf: X509Certificate, intermediate: X509Certificate, host: String): Boolean =
        runCatching {
            if (leaf.issuerX500Principal != intermediate.subjectX500Principal) return false
            leaf.checkValidity()
            base.checkServerTrusted(arrayOf(leaf, intermediate), authType(leaf))
            matchesHost(leaf, host)
        }.getOrDefault(false)

    fun complete(chain: Array<X509Certificate>, pool: List<X509Certificate>): Array<X509Certificate>? {
        if (pool.isEmpty() || chain.isEmpty()) return null
        val candidates = chain.drop(1) + pool
        val out = mutableListOf(chain[0])
        for (step in 0 until 4) {
            val last = out.last()
            if (last.issuerX500Principal == last.subjectX500Principal) break
            val next = candidates.firstOrNull { it.subjectX500Principal == last.issuerX500Principal && it !in out } ?: break
            out += next
        }
        return if (out.size > 1 && out.any { it in pool }) out.toTypedArray() else null
    }

    fun matchesHost(cert: X509Certificate, host: String): Boolean {
        val h = host.lowercase().trimEnd('.').removePrefix("[").removeSuffix("]")
        val ip = h.contains(':') || h.all { it.isDigit() || it == '.' }
        for (entry in cert.subjectAlternativeNames.orEmpty()) {
            val type = entry.getOrNull(0) as? Int ?: continue
            val value = (entry.getOrNull(1) as? String)?.lowercase()?.trimEnd('.') ?: continue
            if (ip && type == 7 && value == h) return true
            if (!ip && type == 2 && dnsMatches(value, h)) return true
        }
        return false
    }

    private fun dnsMatches(pattern: String, host: String): Boolean {
        if (!pattern.startsWith("*.")) return pattern == host
        val suffix = pattern.substring(1)
        return host.endsWith(suffix) && host.length > suffix.length && host.indexOf('.') == host.length - suffix.length
    }
}
