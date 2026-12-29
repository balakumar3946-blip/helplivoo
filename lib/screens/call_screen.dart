import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../config.dart';
import '../models/annotation.dart';
import '../services/call_service.dart';
import '../services/translation_service.dart';
import '../widgets/chat_panel.dart';
import '../widgets/video_stage.dart';
import '../l10n.dart';

/// The live support screen, shared by customer and technician.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.call});

  final CallService call;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Tool _tool = Tool.pointer;
  int _color = annotationColors.first;
  bool _endDialogShown = false;

  CallService get call => widget.call;
  bool get isTech => call.role == Role.technician;

  StreamSubscription<String>? _noticeSub;

  @override
  void initState() {
    super.initState();
    call.addListener(_onCallChanged);
    _noticeSub = call.notices.listen((text) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(text), duration: const Duration(seconds: 5)));
    });
  }

  @override
  void dispose() {
    _noticeSub?.cancel();
    call.removeListener(_onCallChanged);
    call.dispose();
    call.translation.dispose();
    super.dispose();
  }

  void _onCallChanged() {
    if (call.status == CallStatus.ended && !_endDialogShown && mounted) {
      _endDialogShown = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(tr(call.myLang, 'sessionEnded')),
          content: Text(tr(call.myLang, 'thanks')),
          actions: [
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _leave();
              },
              child: Text(tr(call.myLang, 'ok')),
            ),
          ],
        ),
      );
    }
  }

  /// Technicians go back to their queue; customers to the start screen.
  void _leave() {
    if (isTech) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  Future<void> _confirmHangUp() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(call.myLang, 'endQ')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(call.myLang, 'cancel'))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(call.myLang, 'end'))),
        ],
      ),
    );
    if (ok == true) await call.hangUp();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmHangUp();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: ListenableBuilder(
          listenable: call,
          builder: (context, _) => Stack(children: [
            Positioned.fill(
              child: VideoStage(
                call: call,
                canDraw: isTech,
                tool: _tool,
                color: _color,
              ),
            ),
            Positioned(top: 0, left: 0, right: 0, child: _topBar()),
            if (call.frozen) _frozenBanner(),
            if (!isTech && call.status == CallStatus.waiting) _waitingCard(),
            if (call.status == CallStatus.failed) _errorCard(),
            if (isTech &&
                call.status == CallStatus.connecting &&
                call.videoSize.width == 0)
              const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(color: Colors.white),
                  SizedBox(height: 12),
                  Text('Connecting to customer…',
                      style: TextStyle(color: Colors.white)),
                ]),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: call.chatOpen
                  ? SizedBox(
                      height: MediaQuery.of(context).size.height * 0.5,
                      child: ChatPanel(
                        call: call,
                        onClose: () => call.setChatOpen(false),
                      ),
                    )
                  : _bottomControls(),
            ),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------

  Widget _topBar() {
    final (label, color) = switch (call.status) {
      CallStatus.waiting => (tr(call.myLang, 'waitingTech'), Colors.orange),
      CallStatus.connecting => (tr(call.myLang, 'connecting'), Colors.orange),
      CallStatus.connected => (tr(call.myLang, 'live'), Colors.green),
      CallStatus.reconnecting => (tr(call.myLang, 'reconnecting'), Colors.orange),
      CallStatus.ended => (tr(call.myLang, 'ended'), Colors.grey),
      CallStatus.failed => (tr(call.myLang, 'connProblem'), Colors.red),
    };
    final who = call.peerName;
    final lang = supportedLanguages[call.peerLang]?.split(' (').first;
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, MediaQuery.of(context).padding.top + 8, 16, 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Row(children: [
        Image.asset('assets/mark.png', height: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(call.topic.isEmpty ? AppConfig.appName : call.topic,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
            Text(
              [
                if (who != null) who,
                if (lang != null) lang,
                '${tr(call.myLang, 'code')} ${call.code}',
              ].join(' · '),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(12)),
          child: Text(label,
              style: const TextStyle(color: Colors.white, fontSize: 12)),
        ),
      ]),
    );
  }

  Widget _frozenBanner() {
    final text = isTech
        ? (call.frozenImage == null
            ? 'Freezing view…'
            : 'View frozen — draw on it. Tap ▶ to go live.')
        : tr(call.myLang, 'frozenCustomer');
    return Positioned(
      top: MediaQuery.of(context).padding.top + 70,
      left: 16,
      right: 16,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppConfig.blue.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          const Icon(Icons.pause_circle, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(
              child: Text(text, style: const TextStyle(color: Colors.white))),
        ]),
      ),
    );
  }

  Widget _waitingCard() {
    return Center(
      child: Card(
        margin: const EdgeInsets.all(24),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.support_agent, size: 40, color: AppConfig.blue),
            const SizedBox(height: 12),
            Text(
              tr(call.myLang, 'waitingMsg'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ]),
        ),
      ),
    );
  }

  Widget _errorCard() {
    return Center(
      child: Card(
        margin: const EdgeInsets.all(24),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 40),
            const SizedBox(height: 8),
            Text(call.error ?? tr(call.myLang, 'somethingWrong'),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _leave,
              child: Text(tr(call.myLang, 'back')),
            ),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------

  Widget _bottomControls() {
    return Container(
      padding: EdgeInsets.fromLTRB(
          8, 16, 8, MediaQuery.of(context).padding.bottom + 10),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (isTech) _drawingToolbar(),
        if (isTech) const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _round(
            icon: call.micOn ? Icons.mic : Icons.mic_off,
            label: tr(call.myLang, call.micOn ? 'mute' : 'unmute'),
            onTap: call.toggleMic,
            active: !call.micOn,
          ),
          // Browsers can't switch the phone's flashlight on.
          if (isTech || !kIsWeb)
            _round(
              icon: call.torchOn ? Icons.flashlight_on : Icons.flashlight_off,
              label: tr(call.myLang, 'light'),
              onTap: call.toggleTorch,
              active: call.torchOn,
            ),
          _round(
            icon: Icons.cameraswitch,
            label: tr(call.myLang, 'camera'),
            onTap: call.switchCamera,
          ),
          Badge(
            isLabelVisible: call.unread > 0,
            label: Text('${call.unread}'),
            child: _round(
              icon: Icons.translate,
              label: tr(call.myLang, 'chat'),
              onTap: () => call.setChatOpen(true),
            ),
          ),
          _round(
            icon: Icons.call_end,
            label: tr(call.myLang, 'end'),
            onTap: _confirmHangUp,
            color: Colors.red,
          ),
        ]),
      ]),
    );
  }

  Widget _drawingToolbar() {
    Widget toolBtn(Tool t, IconData icon, String tip) => IconButton(
          tooltip: tip,
          isSelected: _tool == t,
          style: IconButton.styleFrom(
            backgroundColor:
                _tool == t ? Colors.white : Colors.white.withValues(alpha: 0.15),
            foregroundColor: _tool == t ? Colors.black : Colors.white,
          ),
          icon: Icon(icon),
          onPressed: () => setState(() => _tool = t),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(30),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          toolBtn(Tool.pointer, Icons.ads_click, 'Pointer'),
          toolBtn(Tool.arrow, Icons.north_east, 'Arrow (numbered)'),
          toolBtn(Tool.circle, Icons.circle_outlined, 'Circle'),
          toolBtn(Tool.pen, Icons.gesture, 'Draw'),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: () => setState(() {
              final i = annotationColors.indexOf(_color);
              _color = annotationColors[(i + 1) % annotationColors.length];
            }),
            child: Container(
              width: 30,
              height: 30,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: Color(_color),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Undo',
            color: Colors.white,
            icon: const Icon(Icons.undo),
            onPressed: call.undo,
          ),
          IconButton(
            tooltip: 'Clear all',
            color: Colors.white,
            icon: const Icon(Icons.delete_sweep),
            onPressed: call.clearShapes,
          ),
          IconButton(
            tooltip: call.frozen ? 'Go live' : 'Freeze view',
            color: call.frozen ? Colors.amber : Colors.white,
            icon: Icon(call.frozen ? Icons.play_circle : Icons.pause_circle),
            onPressed: () => call.setFreeze(!call.frozen),
          ),
        ]),
      ),
    );
  }

  Widget _round({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    Color? color,
  }) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Material(
        color: color ?? (active ? Colors.white : Colors.white24),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Icon(icon,
                color: active && color == null ? Colors.black : Colors.white),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
    ]);
  }
}
