class ChatMessage {
  final String id;
  final String text; // as written by the sender
  final String lang; // sender's language code, e.g. "en"
  final bool mine;
  final DateTime time;
  String? translated; // translation for the reader
  bool notTranslated = false; // translation failed (shown as a warning)

  ChatMessage({
    required this.id,
    required this.text,
    required this.lang,
    required this.mine,
    DateTime? time,
    this.translated,
  }) : time = time ?? DateTime.now();
}
