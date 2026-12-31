package com.meetnote.meetnote

import android.icu.text.Transliterator
import android.os.Build
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.languageid.LanguageIdentificationOptions
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Translation on the phone with Google ML Kit, for lib/services/translator.dart.
 * What is said stays on the phone; only the language models are downloaded.
 */
class Translate(messenger: BinaryMessenger) {
    private val translators = HashMap<String, Translator>()
    private val identifier by lazy {
        LanguageIdentification.getClient(
            LanguageIdentificationOptions.Builder().setConfidenceThreshold(0.01f).build(),
        )
    }

    /** ML Kit writes simplified Chinese; the app's Chinese is traditional. */
    private val traditional: Transliterator? by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            runCatching { Transliterator.getInstance("Simplified-Traditional") }.getOrNull()
        } else {
            null
        }
    }

    init {
        MethodChannel(messenger, "meetnote/translate").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "models" ->
                        RemoteModelManager.getInstance()
                            .getDownloadedModels(TranslateRemoteModel::class.java)
                            .addOnSuccessListener { m -> result.success(m.map { it.language }) }
                            .addOnFailureListener { fail(result, it) }
                    "download" ->
                        RemoteModelManager.getInstance()
                            .download(model(call.argument("lang")!!), DownloadConditions.Builder().build())
                            .addOnSuccessListener { result.success(null) }
                            .addOnFailureListener { fail(result, it) }
                    "delete" -> {
                        close()
                        RemoteModelManager.getInstance()
                            .deleteDownloadedModel(model(call.argument("lang")!!))
                            .addOnSuccessListener { result.success(null) }
                            .addOnFailureListener { fail(result, it) }
                    }
                    "identify" ->
                        identifier.identifyPossibleLanguages(call.argument<String>("text")!!)
                            .addOnSuccessListener { l ->
                                result.success(l.associate { it.languageTag to it.confidence.toDouble() })
                            }
                            .addOnFailureListener { fail(result, it) }
                    "translate" -> {
                        val to = call.argument<String>("to")!!
                        translator(call.argument("from")!!, to)
                            .translate(call.argument("text")!!)
                            .addOnSuccessListener { text ->
                                result.success(if (to == "zh") traditional?.transliterate(text) ?: text else text)
                            }
                            .addOnFailureListener { fail(result, it) }
                    }
                    "close" -> {
                        close()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                fail(result, e)
            }
        }
    }

    private fun fail(result: MethodChannel.Result, e: Exception) =
        result.error("translate_failed", e.message, null)

    private fun model(lang: String) = TranslateRemoteModel.Builder(lang).build()

    private fun translator(from: String, to: String) =
        translators.getOrPut("$from>$to") {
            Translation.getClient(
                TranslatorOptions.Builder().setSourceLanguage(from).setTargetLanguage(to).build(),
            )
        }

    /** Frees the models' memory; they load again when next used. */
    private fun close() {
        translators.values.forEach { it.close() }
        translators.clear()
    }
}
