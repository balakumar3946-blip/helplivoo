import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:http/http.dart' as http;

/// Languages shown in the app. ML Kit supports ~50; add more here as needed.
const supportedLanguages = <String, String>{
  'en': 'English',
  'pt': 'Português (Portuguese)',
  'es': 'Español (Spanish)',
  'zh': '中文 (Chinese)',
  'ja': '日本語 (Japanese)',
  'hi': 'हिन्दी (Hindi)',
};

const _mlkit = <String, TranslateLanguage>{
  'en': TranslateLanguage.english,
  'pt': TranslateLanguage.portuguese,
  'es': TranslateLanguage.spanish,
  'zh': TranslateLanguage.chinese,
  'ja': TranslateLanguage.japanese,
  'hi': TranslateLanguage.hindi,
};

/// Free on-device translation. Each language model (~30 MB) downloads once
/// and then works offline.
class TranslationService {
  final _translators = <String, OnDeviceTranslator>{};
  final _models = OnDeviceTranslatorModelManager();
  final _ready = <String, Future<bool>>{};

  /// Makes sure a language model is on the phone (downloads it once,
  /// ~30 MB). Returns false if it could not be downloaded right now.
  Future<bool> prepare(String lang) {
    if (kIsWeb) return Future.value(false); // web: online translation only
    final l = _mlkit[lang];
    if (l == null) return Future.value(false);
    return _ready.putIfAbsent(lang, () async {
      try {
        if (!await _models.isModelDownloaded(l.bcpCode)) {
          await _models
              .downloadModel(l.bcpCode, isWifiRequired: false)
              .timeout(const Duration(minutes: 2));
        }
        return await _models.isModelDownloaded(l.bcpCode);
      } catch (_) {
        return false;
      }
    }).then((ok) {
      if (!ok) _ready.remove(lang); // try again next time
      return ok;
    });
  }

  /// Downloads every language pack in the background (technician phones,
  /// so any customer language is ready before the call).
  void prepareAll() {
    for (final l in supportedLanguages.keys) {
      prepare(l);
    }
  }

  Future<bool> _isReady(String lang) async {
    if (kIsWeb) return false;
    final l = _mlkit[lang];
    if (l == null) return false;
    try {
      return await _models.isModelDownloaded(l.bcpCode);
    } catch (_) {
      return false;
    }
  }

  /// Translates [text]. Uses the free on-device packs when they are on the
  /// phone; until then (or if they fail) uses an online translator, so a
  /// message is never left untranslated just because a 30 MB pack is
  /// still downloading. Returns null only if both fail.
  Future<String?> tryTranslate(String text, String from, String to) async {
    if (from == to || text.trim().isEmpty) return text;
    final src = _mlkit[from];
    final dst = _mlkit[to];
    if (src == null || dst == null) return null;

    if (await _isReady(from) && await _isReady(to)) {
      final t = await _onDevice(text, from, to, src, dst);
      if (t != null) return t;
    } else {
      // Keep downloading for next time, but don't make the reader wait.
      prepare(from);
      prepare(to);
    }
    final online = await _online(text, from, to);
    if (online != null || kIsWeb) return online;
    // Last resort: wait for the packs to finish downloading.
    final ready = await Future.wait([prepare(from), prepare(to)])
        .timeout(const Duration(seconds: 90), onTimeout: () => [false]);
    if (ready.contains(false)) return null;
    return _onDevice(text, from, to, src, dst);
  }

  Future<String?> _onDevice(String text, String from, String to,
      TranslateLanguage src, TranslateLanguage dst) async {
    try {
      final t = _translators.putIfAbsent(
        '$from>$to',
        () => OnDeviceTranslator(sourceLanguage: src, targetLanguage: dst),
      );
      final out = await t.translateText(text);
      return out.trim().isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  static const _onlineCodes = <String, String>{
    'en': 'en', 'pt': 'pt-BR', 'es': 'es', 'zh': 'zh-CN', 'ja': 'ja', 'hi': 'hi',
  };

  /// Free online translator (MyMemory), used only while the on-device pack
  /// is not ready. Messages are short support instructions.
  Future<String?> _online(String text, String from, String to) async {
    final a = _onlineCodes[from], b = _onlineCodes[to];
    if (a == null || b == null || text.length > 480) return null;
    try {
      final uri = Uri.https('api.mymemory.translated.net', '/get', {
        'q': text,
        'langpair': '$a|$b',
      });
      final r = await http.get(uri).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if ('${j['responseStatus']}' != '200') return null;
      final t = (j['responseData'] as Map?)?['translatedText'] as String?;
      if (t == null || t.trim().isEmpty || t.startsWith('MYMEMORY')) return null;
      return t
          .replaceAll('&#39;', "'")
          .replaceAll('&quot;', '"')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&');
    } catch (_) {
      return null;
    }
  }

  /// Like [tryTranslate] but falls back to the original text.
  Future<String> translate(String text, String from, String to) async =>
      await tryTranslate(text, from, to) ?? text;

  Future<void> dispose() async {
    if (kIsWeb) return;
    for (final t in _translators.values) {
      await t.close();
    }
    _translators.clear();
  }
}
