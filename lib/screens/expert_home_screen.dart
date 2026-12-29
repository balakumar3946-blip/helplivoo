import 'package:flutter/material.dart';

import '../config.dart';
import '../main.dart';
import '../services/session_service.dart';
import '../services/translation_service.dart';
import '../widgets/language_picker.dart';
import 'invite_screen.dart';
import 'welcome_screen.dart';

/// Expert's home: start a session, see recent ones.
class ExpertHomeScreen extends StatefulWidget {
  const ExpertHomeScreen({super.key});

  @override
  State<ExpertHomeScreen> createState() => _ExpertHomeScreenState();
}

class _ExpertHomeScreenState extends State<ExpertHomeScreen> {
  late String _lang = prefs.getString('expertLang') ?? 'en';
  late String _name = prefs.getString('expertName') ?? SessionService.expertName;

  @override
  void initState() {
    super.initState();
    // Download every language pack so any customer's language is ready.
    TranslationService().prepareAll();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    return h < 12
        ? 'Good morning'
        : h < 18
            ? 'Good afternoon'
            : 'Good evening';
  }

  String get _initials {
    final parts =
        _name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  void _newSession() => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => InviteScreen(expertName: _name, expertLang: _lang)),
      );

  Future<void> _settings() async {
    final nameCtl = TextEditingController(text: _name);
    var lang = _lang;
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('My settings',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: nameCtl,
              decoration:
                  const InputDecoration(labelText: 'Name shown to customers'),
            ),
            const SizedBox(height: 12),
            LanguagePicker(
                value: lang, onChanged: (v) => setSheet(() => lang = v)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('Save'),
            ),
            TextButton.icon(
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
              onPressed: () => Navigator.pop(ctx, 'signout'),
            ),
          ]),
        ),
      ),
    );
    if (action == 'save') {
      final n = nameCtl.text.trim();
      setState(() {
        if (n.isNotEmpty) _name = n;
        _lang = lang;
      });
      await prefs.setString('expertName', _name);
      await prefs.setString('expertLang', _lang);
    } else if (action == 'signout') {
      await SessionService.signOut();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const WelcomeScreen()),
          (_) => false);
    }
  }

  String _when(DateTime? t) {
    if (t == null) return '';
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(t.year, t.month, t.day))
        .inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug',
      'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[t.month - 1]} ${t.day}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<List<SessionInfo>>(
          stream: SessionService.mySessions(),
          builder: (context, snap) {
            final all = snap.data ?? const <SessionInfo>[];
            final done = all.where((s) => s.answeredAt != null).toList();
            final now = DateTime.now();
            final thisMonth = done
                .where((s) =>
                    s.answeredAt!.year == now.year &&
                    s.answeredAt!.month == now.month)
                .length;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: [
                Row(children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_greeting,
                              style: const TextStyle(color: Color(0xFF5B6575))),
                          Text(_name,
                              style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  color: AppConfig.navy)),
                        ]),
                  ),
                  IconButton.filled(
                    tooltip: 'My settings',
                    style: IconButton.styleFrom(
                        backgroundColor: AppConfig.navy,
                        minimumSize: const Size(46, 46)),
                    onPressed: _settings,
                    icon: Text(_initials,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                  ),
                ]),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppConfig.navy,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Start a support call',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 21,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        const Text(
                            'Get a link to send by text, WhatsApp or email. '
                            'Your customer joins from their browser.',
                            style: TextStyle(color: Color(0xFFC9D1DC))),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: AppConfig.orange),
                          onPressed: _newSession,
                          icon: const Icon(Icons.add),
                          label: const Text('New session'),
                        ),
                      ]),
                ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E5EA)),
                  ),
                  child: Row(children: [
                    const Text('Early access',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text('$thisMonth calls this month · free',
                        style: const TextStyle(color: Color(0xFF4A5565))),
                  ]),
                ),
                const SizedBox(height: 22),
                const Text('Recent sessions',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                if (snap.hasError)
                  Text('Could not load sessions: ${snap.error}',
                      style: const TextStyle(color: Color(0xFFB42318)))
                else if (!snap.hasData)
                  const Center(child: CircularProgressIndicator())
                else if (done.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                        'No calls yet. Tap "New session" to help your first customer.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF5B6575))),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E5EA)),
                    ),
                    child: Column(children: [
                      for (final (i, s) in done.indexed) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFFEEF1F5),
                            child: Text(
                                s.customerName.isEmpty
                                    ? '?'
                                    : s.customerName[0].toUpperCase(),
                                style: const TextStyle(color: AppConfig.navy)),
                          ),
                          title: Text(s.customerName.isEmpty
                              ? 'Customer'
                              : s.customerName),
                          subtitle: Text(
                              s.topic.isEmpty
                                  ? (supportedLanguages[s.customerLang] ??
                                      s.customerLang)
                                  : s.topic,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          trailing: Text(
                            [
                              _when(s.answeredAt),
                              if (s.duration != null)
                                '${s.duration!.inMinutes.clamp(1, 999)} min',
                            ].join(' · '),
                            style: const TextStyle(
                                fontSize: 12.5, color: Color(0xFF5B6575)),
                          ),
                        ),
                      ],
                    ]),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
