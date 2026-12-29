import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../config.dart';
import '../l10n.dart';
import '../main.dart';
import '../services/call_service.dart';
import '../services/session_service.dart';
import '../services/translation_service.dart';
import '../widgets/language_picker.dart';
import 'call_screen.dart';

/// The customer's start: opened from the expert's link (web page) or from
/// "I have a support code" in the app. Language first, then name, then
/// one button that opens the camera.
class CustomerJoinScreen extends StatefulWidget {
  const CustomerJoinScreen({super.key, this.initialCode});

  final String? initialCode;

  @override
  State<CustomerJoinScreen> createState() => _CustomerJoinScreenState();
}

class _CustomerJoinScreenState extends State<CustomerJoinScreen> {
  late final _code = TextEditingController(text: widget.initialCode ?? '');
  final _name = TextEditingController(text: prefs.getString('customerName'));
  late String _lang = _initialLang();
  String? _expertName;
  String? _error;
  bool _busy = false;

  /// The phone's language when we support it, else English.
  static String _initialLang() {
    final saved = prefs.getString('customerLang');
    if (saved != null && supportedLanguages.containsKey(saved)) return saved;
    final device =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    return supportedLanguages.containsKey(device) ? device : 'en';
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialCode != null) _lookUp(widget.initialCode!);
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  String get _cleanCode => _code.text.replaceAll(RegExp(r'\D'), '');

  Future<void> _lookUp(String code) async {
    try {
      final name = await SessionService.check(code);
      if (mounted) setState(() {
        _expertName = name;
        _error = null;
      });
    } on SessionError catch (e) {
      if (mounted) setState(() => _error = _errorText(e.key));
    } catch (_) {
      if (mounted) setState(() => _error = _errorText('network'));
    }
  }

  String _errorText(String key) => tr(_lang, switch (key) {
        'notFound' => 'errNotFound',
        'expired' => 'errExpired',
        'taken' => 'errTaken',
        _ => 'errNetwork',
      });

  Future<void> _join() async {
    final code = _cleanCode;
    final name = _name.text.trim();
    if (code.length != 6) return _snack(tr(_lang, 'needCode'));
    if (name.isEmpty) return _snack(tr(_lang, 'needName'));
    setState(() {
      _busy = true;
      _error = null;
    });
    await prefs.setString('customerName', name);
    await prefs.setString('customerLang', _lang);
    try {
      await SessionService.check(code);
      await SessionService.claim(code, customerName: name, lang: _lang);
    } on SessionError catch (e) {
      setState(() {
        _busy = false;
        _error = _errorText(e.key);
      });
      return;
    } catch (_) {
      setState(() {
        _busy = false;
        _error = _errorText('network');
      });
      return;
    }
    final call = CallService(
      role: Role.customer,
      code: code,
      myLang: _lang,
      translation: TranslationService(),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    Navigator.push(
        context, MaterialPageRoute(builder: (_) => CallScreen(call: call)));
    call.startAsCustomer();
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final title = (_expertName ?? '').isNotEmpty
        ? tr(_lang, 'joinTitle', {'n': _expertName!})
        : tr(_lang, 'joinTitleNoName');
    return Scaffold(
      appBar: kIsWeb ? null : AppBar(),
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Image.asset('assets/logo.png', width: 170),
                ),
                const SizedBox(height: 24),
                Text(title,
                    style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: AppConfig.navy,
                        height: 1.2)),
                const SizedBox(height: 12),
                Text(tr(_lang, 'joinIntro'),
                    style: const TextStyle(
                        fontSize: 16, height: 1.45, color: Color(0xFF3A4452))),
                const SizedBox(height: 24),
                LanguagePicker(
                  value: _lang,
                  label: tr(_lang, 'myLanguage'),
                  onChanged: (v) => setState(() => _lang = v),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: tr(_lang, 'yourNameOnly'),
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                ),
                // A link carries the code; typed in only when there is none.
                if (widget.initialCode == null) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    maxLength: 7,
                    style: const TextStyle(fontSize: 20, letterSpacing: 3),
                    decoration: InputDecoration(
                      labelText: tr(_lang, 'enterCode'),
                      prefixIcon: const Icon(Icons.pin_outlined),
                      counterText: '',
                    ),
                    onChanged: (_) {
                      if (_cleanCode.length == 6) _lookUp(_cleanCode);
                    },
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(_error!,
                      style: const TextStyle(color: Color(0xFFB42318))),
                ],
                const SizedBox(height: 28),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: AppConfig.orange,
                      minimumSize: const Size.fromHeight(58)),
                  onPressed: _busy ? null : _join,
                  icon: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.photo_camera_outlined),
                  label: Text(tr(_lang, 'joinBtn')),
                ),
                const SizedBox(height: 14),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.verified_user_outlined,
                      size: 18, color: Color(0xFF15803D)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        kIsWeb
                            ? tr(_lang, 'noInstall')
                            : tr(_lang, 'privacy'),
                        style: const TextStyle(
                            fontSize: 13, color: Color(0xFF4A5565))),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
