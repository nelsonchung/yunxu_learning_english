package com.yunxu.yunxulearn

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.math.BigInteger
import java.security.GeneralSecurityException
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.Signature
import java.security.spec.RSAPublicKeySpec

internal class ChatGptOAuth(private val activity: Activity) {
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(true)
            "openAuthorize" -> openAuthorize(call.argument<String>("url"), result)
            "closeAuthorize" -> result.success(null)
            "createProofKey" -> result.success(createProofKey())
            "verifyIdTokenSignature" -> result.success(verifySignature(call))
            else -> result.notImplemented()
        }
    }

    private fun openAuthorize(url: String?, result: MethodChannel.Result) {
        val uri = url?.let(Uri::parse)
        if (uri == null || uri.scheme != "https" || uri.encodedAuthority != "auth.openai.com" ||
            uri.encodedPath != "/api/accounts/authorize" || uri.fragment != null
        ) {
            result.error("invalid_configuration", null, null)
            return
        }

        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
            result.success("opened")
        } catch (_: ActivityNotFoundException) {
            result.error("presentation_unavailable", "No browser can open the ChatGPT sign-in page.", null)
        }
    }

    private fun createProofKey(): Map<String, String> {
        val flags = Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP
        val randomBytes = ByteArray(32).also(SecureRandom()::nextBytes)
        val verifier = Base64.encodeToString(randomBytes, flags)
        val digest = MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII))
        return mapOf("verifier" to verifier, "challenge" to Base64.encodeToString(digest, flags))
    }

    private fun verifySignature(call: MethodCall): Boolean {
        val modulus = call.argument<ByteArray>("modulus") ?: return false
        val exponent = call.argument<ByteArray>("exponent") ?: return false
        val message = call.argument<ByteArray>("message") ?: return false
        val signature = call.argument<ByteArray>("signature") ?: return false
        if (modulus.size !in 256..1024 || exponent.size !in 1..8 ||
            message.isEmpty() || signature.size != modulus.size
        ) return false

        return try {
            val keySpec = RSAPublicKeySpec(BigInteger(1, modulus), BigInteger(1, exponent))
            val key = KeyFactory.getInstance("RSA").generatePublic(keySpec)
            Signature.getInstance("SHA256withRSA").run {
                initVerify(key)
                update(message)
                verify(signature)
            }
        } catch (_: GeneralSecurityException) {
            false
        }
    }
}
