import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:image/image.dart' as img;
import 'package:sensors_plus/sensors_plus.dart';

import '../config.dart';
import '../models/annotation.dart';
import '../models/chat_message.dart';
import 'translation_service.dart';
import '../l10n.dart';

enum Role { customer, technician }

enum CallStatus { waiting, connecting, connected, reconnecting, ended, failed }

/// Runs one support call: WebRTC video/audio between the two phones,
/// Firestore for the handshake, and a data channel that carries pointer,
/// drawings, freeze-frames, chat and remote controls in real time.
class CallService extends ChangeNotifier {
  CallService({
    required this.role,
    required this.code,
    required this.myLang,
    required this.translation,
  });

  final Role role;
  final String code;
  final String myLang;
  final TranslationService translation;

  String? peerLang;
  String? peerName;
  String topic = '';

  // ---- WebRTC ----
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream; // the other person's voice (and video)

  /// True once the other person's microphone is coming through.
  bool get hasRemoteAudio =>
      _remoteStream?.getAudioTracks().isNotEmpty ?? false;
  RTCDataChannel? _dc;
  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();
  final _subs = <StreamSubscription>[];
  bool _disposed = false;

  CallStatus status = CallStatus.waiting;
  String? error;

  // ---- Shared drawing state ----
  final shapes = <Shape>[];
  Offset? pointer;
  Timer? _pointerHide;
  StreamSubscription<GyroscopeEvent>? _gyro;
  int _movingSamples = 0;
  DateTime _lastPointerSend = DateTime.fromMillisecondsSinceEpoch(0);

  // ---- Freeze frame ----
  bool frozen = false;
  Uint8List? frozenImage;
  Size? frozenSize;
  final _frameChunks = <String, List<String?>>{};

  // ---- Chat ----
  final messages = <ChatMessage>[];
  int unread = 0;
  bool chatOpen = false;

  // ---- Controls ----
  bool micOn = true;
  bool torchOn = false;

  /// Short messages for the call screen to show (e.g. "using phone camera").
  final _notices = StreamController<String>.broadcast();
  Stream<String> get notices => _notices.stream;
  void _notice(String key) {
    if (!_disposed) _notices.add(tr(myLang, key));
  }

  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.collection('sessions').doc(code);

  /// The video both people look at: the customer's camera.
  RTCVideoRenderer get videoRenderer =>
      role == Role.customer ? localRenderer : remoteRenderer;

  Size get videoSize => Size(videoRenderer.videoWidth.toDouble(),
      videoRenderer.videoHeight.toDouble());

  bool get channelOpen => _dc?.state == RTCDataChannelState.RTCDataChannelOpen;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ------------------------------------------------------------------
  // Setup
  // ------------------------------------------------------------------

  Future<void> _init() async {
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    localRenderer.onResize = _notify;
    remoteRenderer.onResize = _notify;
    _pc = await createPeerConnection(AppConfig.iceServers);
    _pc!.onConnectionState = (s) {
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          status = CallStatus.connected;
          _watchMotion();
          // Android may reset audio routing when the call starts, so turn
          // the loudspeaker on again once both phones are connected.
          _enableSpeaker();
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          if (status == CallStatus.connected) status = CallStatus.reconnecting;
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          status = CallStatus.failed;
          error = tr(myLang, 'connLost');
          break;
        default:
          break;
      }
      _notify();
    };
    translation.prepare(myLang);
  }

  void _listenCandidates(String collection) {
    _subs.add(_doc.collection(collection).snapshots().listen((qs) {
      for (final ch in qs.docChanges) {
        if (ch.type != DocumentChangeType.added) continue;
        final m = ch.doc.data();
        if (m == null) continue;
        _pc?.addCandidate(RTCIceCandidate(
          m['candidate'] as String?,
          m['sdpMid'] as String?,
          m['sdpMLineIndex'] as int?,
        ));
      }
    }));
  }

  void _publishCandidates(String collection) {
    _pc!.onIceCandidate = (c) {
      if (c.candidate == null) return;
      _doc.collection(collection).add({
        'candidate': c.candidate,
        'sdpMid': c.sdpMid,
        'sdpMLineIndex': c.sdpMLineIndex,
      });
    };
  }

  /// Customer: open the back camera, publish an offer, wait for a technician.
  Future<void> startAsCustomer() async {
    try {
      await _init();
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': _audioConstraints,
        'video': {
          'facingMode': 'environment',
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
          'frameRate': {'ideal': 24},
        },
      });
      localRenderer.srcObject = _localStream;
      for (final t in _localStream!.getTracks()) {
        await _pc!.addTrack(t, _localStream!);
      }
      // Technician's voice. Android plays remote audio automatically; we keep
      // a reference so it stays alive for the whole call.
      _pc!.onTrack = (e) {
        if (e.streams.isNotEmpty) _remoteStream = e.streams.first;
      };
      _setupDataChannel(await _pc!.createDataChannel(
          'helplivoo', RTCDataChannelInit()..ordered = true));
      _publishCandidates('customerCandidates');

      final offer = await _pc!.createOffer();
      await _pc!.setLocalDescription(offer);
      await _doc.update({
        'offer': {'sdp': offer.sdp, 'type': offer.type},
      });
      _enableSpeaker();

      var answered = false;
      _subs.add(_doc.snapshots().listen((snap) async {
        final d = snap.data();
        if (d == null) return _endedByPeer();
        topic = (d['topic'] as String?) ?? topic;
        peerName = d['techName'] as String?;
        final tl = d['techLang'] as String?;
        if (tl != null && tl != peerLang) {
          peerLang = tl;
          translation.prepare(tl);
        }
        if (!answered && d['answer'] != null) {
          answered = true;
          status = CallStatus.connecting;
          final a = d['answer'] as Map<String, dynamic>;
          await _pc!.setRemoteDescription(
              RTCSessionDescription(a['sdp'] as String, a['type'] as String));
          _listenCandidates('techCandidates');
        }
        if (d['status'] == 'ended') return _endedByPeer();
        _notify();
      }));
      _notify();
    } catch (e) {
      _fail('${tr(myLang, 'cameraFail')} $e');
    }
  }

  /// Technician: answer the customer's offer.
  Future<void> joinAsTechnician({required String techName}) async {
    try {
      await _init();
      var d = (await _doc.get()).data();
      if (d == null) throw Exception('No session found for code $code.');
      if (d['offer'] == null && d['status'] == 'waiting') {
        // The customer's camera may still be starting - wait briefly.
        final snap = await _doc
            .snapshots()
            .firstWhere((s) => s.data()?['offer'] != null)
            .timeout(const Duration(seconds: 25), onTimeout: () => throw Exception(
                'The customer has not started their camera yet. Try again shortly.'));
        d = snap.data()!;
      }
      if (d['status'] == 'ended') throw Exception('This session has ended.');
      final myUid = FirebaseAuth.instance.currentUser?.uid;
      if (d['status'] == 'active' && d['techUid'] != myUid) {
        throw Exception('${d['techName'] ?? 'Another technician'} '
            'is already helping this customer.');
      }
      if (d['offer'] == null) throw Exception('This session is not available.');
      topic = (d['topic'] as String?) ?? '';
      peerName = d['customerName'] as String?;
      peerLang = (d['customerLang'] as String?) ?? 'en';
      translation.prepare(peerLang!);
      status = CallStatus.connecting;
      _notify();

      _localStream = await navigator.mediaDevices
          .getUserMedia({'audio': _audioConstraints, 'video': false});
      for (final t in _localStream!.getTracks()) {
        await _pc!.addTrack(t, _localStream!);
      }
      _pc!.onTrack = (e) {
        if (e.streams.isNotEmpty) _remoteStream = e.streams.first;
        if (e.track.kind == 'video' && e.streams.isNotEmpty) {
          remoteRenderer.srcObject = e.streams.first;
          _notify();
        }
      };
      _pc!.onDataChannel = _setupDataChannel;
      _publishCandidates('techCandidates');

      final o = d['offer'] as Map<String, dynamic>;
      await _pc!.setRemoteDescription(
          RTCSessionDescription(o['sdp'] as String, o['type'] as String));
      final answer = await _pc!.createAnswer();
      await _pc!.setLocalDescription(answer);
      await _doc.update({
        'answer': {'sdp': answer.sdp, 'type': answer.type},
        'status': 'active',
        'techUid': FirebaseAuth.instance.currentUser?.uid,
        'techName': techName,
        'techLang': myLang,
        'answeredAt': FieldValue.serverTimestamp(),
      });
      _listenCandidates('customerCandidates');
      _enableSpeaker();

      _subs.add(_doc.snapshots().listen((s) {
        final data = s.data();
        if (data == null || data['status'] == 'ended') _endedByPeer();
      }));
    } catch (e) {
      _fail('$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// Echo cancellation matters because both phones use the loudspeaker.
  static const _audioConstraints = {
    'echoCancellation': true,
    'noiseSuppression': true,
    'autoGainControl': true,
  };

  void _enableSpeaker() {
    if (kIsWeb) return; // the browser chooses the speaker
    Helper.setSpeakerphoneOn(true).catchError((_) {});
  }

  void _fail(String msg) {
    error = msg;
    status = CallStatus.failed;
    _notify();
  }

  // ------------------------------------------------------------------
  // Data channel protocol
  // ------------------------------------------------------------------

  void _setupDataChannel(RTCDataChannel ch) {
    _dc = ch;
    ch.onDataChannelState = (s) {
      if (s == RTCDataChannelState.RTCDataChannelOpen) {
        _send({'t': 'hello', 'lang': myLang});
      }
      _notify();
    };
    ch.onMessage = (m) {
      if (m.isBinary) return;
      try {
        _onMessage(jsonDecode(m.text) as Map<String, dynamic>);
      } catch (e) {
        debugPrint('Bad message: $e');
      }
    };
  }

  void _send(Map<String, dynamic> msg) {
    if (channelOpen) _dc!.send(RTCDataChannelMessage(jsonEncode(msg)));
  }

  void _onMessage(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'hello':
        peerLang = m['lang'] as String? ?? peerLang;
        if (peerLang != null) translation.prepare(peerLang!);
        break;
      case 'shape':
        _upsertShape(Shape.fromJson(m['s'] as Map<String, dynamic>));
        break;
      case 'undo':
        shapes.removeWhere((s) => s.id == m['id']);
        break;
      case 'clear':
        shapes.clear();
        break;
      case 'ptr':
        final x = (m['x'] as num?)?.toDouble();
        final y = (m['y'] as num?)?.toDouble();
        _showPointer(x == null || y == null ? null : Offset(x, y));
        break;
      case 'freeze':
        if (m['on'] == true) {
          _freezeOnCustomer();
        } else {
          _unfreezeLocal();
        }
        break;
      case 'frame':
        _receiveFrameChunk(m);
        break;
      case 'chat':
        _receiveChat(m);
        break;
      case 'torch':
        _setTorchLocal(m['on'] == true);
        break;
      case 'cam':
        switchCameraLocal();
        break;
      case 'end':
        _endedByPeer();
        return;
    }
    _notify();
  }

  // ------------------------------------------------------------------
  // Drawing (technician sends, both display)
  // ------------------------------------------------------------------

  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(999)}';

  void _upsertShape(Shape s) {
    final i = shapes.indexWhere((e) => e.id == s.id);
    if (i >= 0) {
      shapes[i] = s;
    } else {
      shapes.add(s);
    }
  }

  /// Adds or updates a shape and sends it to the other phone.
  void putShape(Shape s) {
    _upsertShape(s);
    _send({'t': 'shape', 's': s.toJson()});
    _notify();
  }

  void undo() {
    if (shapes.isEmpty) return;
    final id = shapes.removeLast().id;
    _send({'t': 'undo', 'id': id});
    _notify();
  }

  void clearShapes() {
    shapes.clear();
    _send({'t': 'clear'});
    _notify();
  }

  /// Live laser pointer. Throttled to ~30 updates per second.
  void movePointer(Offset? p, {bool force = false}) {
    _showPointer(p);
    final now = DateTime.now();
    if (force ||
        p == null ||
        now.difference(_lastPointerSend).inMilliseconds >= 33) {
      _lastPointerSend = now;
      _send({
        't': 'ptr',
        'x': p == null ? null : double.parse(p.dx.toStringAsFixed(4)),
        'y': p == null ? null : double.parse(p.dy.toStringAsFixed(4)),
      });
    }
    _notify();
  }

  void _showPointer(Offset? p) {
    pointer = p;
    _pointerHide?.cancel();
    if (p != null) {
      // Hides automatically if updates stop (e.g. connection hiccup).
      _pointerHide = Timer(const Duration(seconds: 2), () {
        pointer = null;
        _notify();
      });
    }
  }

  // ------------------------------------------------------------------
  // Freeze frame
  // ------------------------------------------------------------------

  /// Technician freezes the customer's view so arrows stay exactly on the
  /// right part even if the customer's hand moves.
  Future<void> setFreeze(bool on) async {
    if (on == frozen) return;
    if (!on) {
      _send({'t': 'freeze', 'on': false});
      _unfreezeLocal();
      _notify();
      return;
    }
    frozen = true;
    shapes.clear();
    _send({'t': 'clear'});
    _send({'t': 'freeze', 'on': true});
    _notify();
    // Instant local snapshot; replaced by the customer's exact frame
    // when it arrives.
    final tracks = remoteRenderer.srcObject?.getVideoTracks() ?? [];
    if (tracks.isNotEmpty) {
      try {
        final buf = await tracks.first.captureFrame();
        await _setFrozenImage(buf.asUint8List());
      } catch (_) {/* customer frame will arrive shortly */}
    }
  }

  Future<void> _freezeOnCustomer() async {
    if (role != Role.customer) return;
    frozen = true;
    shapes.clear();
    _notify();
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    try {
      final raw = (await tracks.first.captureFrame()).asUint8List();
      final jpeg = await compute(_compressFrame, raw);
      await _setFrozenImage(jpeg);
      _sendFrame(jpeg);
    } catch (e) {
      debugPrint('Freeze capture failed: $e');
    }
  }

  void _sendFrame(Uint8List jpeg) {
    final id = newId();
    final b64 = base64Encode(jpeg);
    const size = 12000;
    final n = (b64.length / size).ceil();
    for (var i = 0; i < n; i++) {
      _send({
        't': 'frame',
        'id': id,
        'i': i,
        'n': n,
        'd': b64.substring(i * size, min(b64.length, (i + 1) * size)),
      });
    }
  }

  void _receiveFrameChunk(Map<String, dynamic> m) {
    if (!frozen) return;
    final id = m['id'] as String;
    final n = m['n'] as int;
    final parts = _frameChunks.putIfAbsent(id, () => List.filled(n, null));
    parts[m['i'] as int] = m['d'] as String;
    if (parts.every((p) => p != null)) {
      _frameChunks.remove(id);
      _setFrozenImage(base64Decode(parts.join())).then((_) => _notify());
    }
  }

  Future<void> _setFrozenImage(Uint8List bytes) async {
    final decoded = await decodeImageFromList(bytes);
    if (!frozen) return;
    frozenImage = bytes;
    frozenSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
    _notify();
  }

  void _unfreezeLocal() {
    frozen = false;
    frozenImage = null;
    frozenSize = null;
    shapes.clear();
    _frameChunks.clear();
  }

  // ------------------------------------------------------------------
  // Chat with automatic translation
  // ------------------------------------------------------------------

  /// The sender translates into the other person's language and sends both
  /// texts, so the reader sees their language even if their own phone has
  /// not finished downloading the translation model.
  Future<void> sendChat(String text, {String? lang}) async {
    final t = text.trim();
    if (t.isEmpty) return;
    final msg =
        ChatMessage(id: newId(), text: t, lang: lang ?? myLang, mine: true);
    messages.add(msg);
    _notify();
    final to = peerLang;
    String? tr;
    if (to != null && to != msg.lang) {
      tr = await translation
          .tryTranslate(t, msg.lang, to)
          .timeout(const Duration(seconds: 25), onTimeout: () => null);
      if (tr != null) {
        msg.translated = tr; // shows the technician what the customer reads
      } else {
        msg.notTranslated = true; // the receiver's phone will still try
      }
    }
    _send({
      't': 'chat',
      'id': msg.id,
      'text': t,
      'lang': msg.lang,
      if (tr != null) 'tr': tr,
      if (tr != null) 'trLang': to,
    });
    _notify();
  }

  void _receiveChat(Map<String, dynamic> m) {
    final msg = ChatMessage(
      id: m['id'] as String,
      text: m['text'] as String,
      lang: (m['lang'] as String?) ?? 'en',
      mine: false,
    );
    messages.add(msg);
    if (!chatOpen) unread++;
    final sent = m['tr'] as String?;
    if (sent != null && m['trLang'] == myLang) {
      msg.translated = sent;
      return;
    }
    if (msg.lang == myLang) return;
    _translateIncoming(msg, attempt: 0);
  }

  /// Translates on this phone; retries while the model downloads.
  Future<void> _translateIncoming(ChatMessage msg, {required int attempt}) async {
    final tr = await translation.tryTranslate(msg.text, msg.lang, myLang);
    if (tr != null) {
      msg.translated = tr;
      _notify();
    } else if (attempt < 5 && status != CallStatus.ended) {
      await Future<void>.delayed(const Duration(seconds: 6));
      return _translateIncoming(msg, attempt: attempt + 1);
    } else {
      msg.notTranslated = true;
      _notify();
    }
  }

  void setChatOpen(bool open) {
    chatOpen = open;
    if (open) unread = 0;
    _notify();
  }

  // ------------------------------------------------------------------
  // Controls
  // ------------------------------------------------------------------

  void toggleMic() {
    micOn = !micOn;
    for (final t in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = micOn;
    }
    _notify();
  }

  /// Customer's flashlight. Technicians can switch it remotely.
  void toggleTorch() {
    if (role == Role.technician) {
      torchOn = !torchOn;
      _send({'t': 'torch', 'on': torchOn});
      _notify();
    } else {
      _setTorchLocal(!torchOn);
    }
  }

  Future<void> _setTorchLocal(bool on) async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    try {
      if (await tracks.first.hasTorch()) {
        await tracks.first.setTorch(on);
        torchOn = on;
      }
    } catch (_) {}
    _notify();
  }

  /// Switches front/back camera (technician can request it remotely).
  void switchCamera() {
    if (role == Role.technician) {
      _send({'t': 'cam'});
    } else {
      switchCameraLocal();
    }
  }

  Future<void> switchCameraLocal() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
      torchOn = false;
    } catch (_) {}
    if (shapes.isNotEmpty && !frozen) clearShapes(); // new view, fresh marks
    _notify();
  }

  /// Customer phone: when the camera is moved, the technician's marks no
  /// longer point at the right place, so clear them on both phones.
  /// (Not while frozen - then the picture does not move.)
  void _watchMotion() {
    if (role != Role.customer || _gyro != null || kIsWeb) return;
    try {
      _gyro = gyroscopeEventStream(samplingPeriod: SensorInterval.uiInterval)
          .listen((e) {
        final speed = sqrt(e.x * e.x + e.y * e.y + e.z * e.z); // rad/s
        _movingSamples = speed > 0.9 ? _movingSamples + 1 : 0;
        if (_movingSamples >= 3) {
          _movingSamples = 0;
          if (!frozen && shapes.isNotEmpty) clearShapes();
        }
      }, onError: (_) {});
    } catch (_) {/* phone without a gyroscope */}
  }

  // ------------------------------------------------------------------
  // Ending
  // ------------------------------------------------------------------

  Future<void> hangUp() async {
    _send({'t': 'end'});
    try {
      await _doc.update({
        'status': 'ended',
        'endedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
    status = CallStatus.ended;
    await _cleanup();
    _notify();
  }

  void _endedByPeer() {
    if (status == CallStatus.ended) return;
    status = CallStatus.ended;
    _cleanup();
    _notify();
  }

  Future<void> _cleanup() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _pointerHide?.cancel();
    await _gyro?.cancel();
    _gyro = null;
    try {
      if (torchOn && role == Role.customer) await _setTorchLocal(false);
    } catch (_) {}
    for (final t in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    await _dc?.close();
    _dc = null;
    await _pc?.close();
    _pc = null;
    try {
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
    } catch (_) {/* renderer already disposed */}
  }

  @override
  void dispose() {
    _disposed = true;
    if (status != CallStatus.ended) {
      _send({'t': 'end'});
      _doc.update({'status': 'ended'}).catchError((_) {});
      _cleanup();
    }
    localRenderer.dispose();
    remoteRenderer.dispose();
    _notices.close();
    super.dispose();
  }
}

/// Runs in a background isolate: shrink the snapshot so it sends quickly.
Uint8List _compressFrame(Uint8List raw) {
  final decoded = img.decodeImage(raw);
  if (decoded == null) return raw;
  final resized =
      decoded.width > 960 ? img.copyResize(decoded, width: 960) : decoded;
  return Uint8List.fromList(img.encodeJpg(resized, quality: 72));
}
