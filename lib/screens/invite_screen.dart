import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../services/call_service.dart';
import '../services/session_service.dart';
import '../services/translation_service.dart';
import 'call_screen.dart';

/// Creates a session and shows the link, code and QR code for the
/// customer. Opens the call by itself as soon as the customer joins.
class InviteScreen extends StatefulWidget {
  const InviteScreen(
      {super.key, required this.expertName, required this.expertLang});

  final String expertName;
  final String expertLang;

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  final _customer = TextEditingController();
  final _topic = TextEditingController();
  String? _code;
  String? _error;
  StreamSubscription<SessionInfo?>? _sub;
  bool _joined = false;

  @override
  void initState() {
    super.initState();
    _create();
  }

  @override
  void dispose() {
    _sub?.cancel();
    // Leaving without a call: close the link so nobody can use it.
    if (_code != null && !_joined) SessionService.cancel(_code!);
    _customer.dispose();
    _topic.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _error = null);
    try {
      final code = await SessionService.create(
          expertName: widget.expertName, expertLang: widget.expertLang);
      if (!mounted) return;
      setState(() => _code = code);
      _sub = SessionService.watch(code).listen((s) {
        if (s != null && s.status == 'waiting' && !_joined) _startCall(s);
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// Saves the optional customer name and issue on the session.
  void _saveDetails() {
    final code = _code;
    if (code == null) return;
    FirebaseFirestore.instance.collection('sessions').doc(code).update({
      if (_customer.text.trim().isNotEmpty) 'customerName': _customer.text.trim(),
      'topic': _topic.text.trim(),
    }).catchError((_) {});
  }

  void _startCall(SessionInfo s) {
    _joined = true;
    _sub?.cancel();
    final call = CallService(
      role: Role.technician,
      code: s.code,
      myLang: widget.expertLang,
      translation: TranslationService(),
    )..topic = _topic.text.trim();
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => CallScreen(call: call)));
    call.joinAsTechnician(techName: widget.expertName);
  }

  String get _link => AppConfig.joinLink(_code!);

  String get _message {
    final hi = _customer.text.trim().isEmpty ? 'Hi' : 'Hi ${_customer.text.trim()}';
    return '$hi, ${widget.expertName} can help you live with HelpLivoo. '
        'Tap this link and point your phone camera at the problem: $_link '
        '(code ${_code!}). No app needed.';
  }

  Future<void> _open(Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await SharePlus.instance.share(ShareParams(text: _message));
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return Scaffold(
      appBar: AppBar(title: const Text('New session')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: _customer,
                textCapitalization: TextCapitalization.words,
                onEditingComplete: _saveDetails,
                onTapOutside: (_) => _saveDetails(),
                decoration:
                    const InputDecoration(labelText: 'Customer (optional)'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _topic,
                textCapitalization: TextCapitalization.sentences,
                onEditingComplete: _saveDetails,
                onTapOutside: (_) => _saveDetails(),
                decoration: const InputDecoration(labelText: 'Issue (optional)'),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
            const SizedBox(height: 12),
            FilledButton(onPressed: _create, child: const Text('Try again')),
          ] else if (code == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2E5EA)),
              ),
              child: Column(children: [
                const Text('SESSION CODE',
                    style: TextStyle(
                        fontSize: 12.5,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF5B6575))),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: _link));
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Link copied')));
                  },
                  child: Text('${code.substring(0, 3)} ${code.substring(3)}',
                      style: const TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3,
                          color: AppConfig.navy)),
                ),
                Text(_link.replaceFirst('https://', ''),
                    style: const TextStyle(color: Color(0xFF4A5565))),
                const SizedBox(height: 14),
                QrImageView(
                  data: _link,
                  size: 150,
                  backgroundColor: Colors.white,
                  semanticsLabel: 'QR code that opens the session link',
                ),
                const Text('On site? Let them scan this',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF5B6575))),
              ]),
            ),
            const SizedBox(height: 14),
            Row(children: [
              _share(Icons.sms_outlined, 'Text',
                  () => _open(Uri(scheme: 'sms', queryParameters: {'body': _message}))),
              _share(Icons.chat_outlined, 'WhatsApp',
                  () => _open(Uri.https('wa.me', '/', {'text': _message}))),
              _share(Icons.email_outlined, 'Email', () => _open(Uri(
                  scheme: 'mailto',
                  queryParameters: {
                    'subject': 'Live support from ${widget.expertName}',
                    'body': _message,
                  }))),
              _share(Icons.ios_share, 'More',
                  () => SharePlus.instance.share(ShareParams(text: _message))),
            ]),
            const SizedBox(height: 26),
            const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Text('Waiting for the customer to open the link…',
                  style: TextStyle(color: Color(0xFF4A5565))),
            ]),
            const SizedBox(height: 6),
            const Text(
                'The call starts by itself when they join. '
                'The link works for one hour.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Color(0xFF5B6575))),
          ],
        ],
      ),
    );
  }

  Widget _share(IconData icon, String label, VoidCallback onTap) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(70),
              backgroundColor: Colors.white,
              padding: EdgeInsets.zero,
            ),
            onPressed: onTap,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: AppConfig.navy),
              const SizedBox(height: 4),
              Text(label,
                  style: const TextStyle(fontSize: 12, color: AppConfig.navy)),
            ]),
          ),
        ),
      );
}
