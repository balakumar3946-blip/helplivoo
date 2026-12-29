import 'package:flutter/material.dart';

import '../config.dart';
import '../services/call_service.dart';
import '../services/translation_service.dart';
import '../l10n.dart';

/// Ready-made instructions for technicians. Sent in English and translated
/// automatically into the customer's language on their phone.
const quickPhrases = <String>[
  'Please hold the phone still.',
  'Move the camera closer.',
  'Move the camera back a little.',
  'Please turn off the power.',
  'Please turn the power back on.',
  'Press the button I am pointing at.',
  'Show me the control panel.',
  'Show me the error message on the screen.',
  'Please wait a moment.',
  'The problem is solved. Thank you!',
];

class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key, required this.call, required this.onClose});

  final CallService call;
  final VoidCallback onClose;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? text, String? lang]) {
    widget.call.sendChat(text ?? _input.text, lang: lang);
    if (text == null) _input.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent + 80,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final isTech = call.role == Role.technician;
    final peer = supportedLanguages[call.peerLang] ?? call.peerLang ?? '…';
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 12,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.translate, color: AppConfig.blue),
            title: Text(tr(call.myLang, 'chat')),
            subtitle: Text(tr(call.myLang, 'chatSub', {'p': peer})),
            trailing: IconButton(
              icon: const Icon(Icons.keyboard_arrow_down),
              onPressed: widget.onClose,
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListenableBuilder(
              listenable: call,
              builder: (_, __) => ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                itemCount: call.messages.length,
                itemBuilder: (_, i) {
                  final m = call.messages[i];
                  final showTranslation =
                      m.translated != null && m.translated != m.text;
                  final main = m.mine ? m.text : (m.translated ?? m.text);
                  final sub = m.notTranslated && m.translated == null
                      ? '⚠ ${tr(call.myLang, 'notTranslated')}'
                      : !showTranslation
                          ? null
                          : m.mine
                              ? '${tr(call.myLang, 'theySee')} ${m.translated}'
                              : '${tr(call.myLang, 'original')} ${m.text}';
                  return Align(
                    alignment:
                        m.mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.all(10),
                      constraints: const BoxConstraints(maxWidth: 300),
                      decoration: BoxDecoration(
                        color: m.mine
                            ? AppConfig.blue
                            : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(main,
                              style: TextStyle(
                                  fontSize: 16,
                                  color: m.mine ? Colors.white : Colors.black87)),
                          if (sub != null) ...[
                            const SizedBox(height: 4),
                            Text(sub,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontStyle: FontStyle.italic,
                                    color: m.mine
                                        ? Colors.white70
                                        : Colors.black54)),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          if (isTech)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final p in quickPhrases)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ActionChip(
                        label: Text(p),
                        onPressed: () => _send(p, 'en'),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: tr(widget.call.myLang, 'typeMsg'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: const Icon(Icons.send),
                onPressed: _send,
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
