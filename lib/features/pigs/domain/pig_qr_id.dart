const pigQrSchemePrefix = 'feedsmart://pig/';

String pigQrPayload(String pigQrId) =>
    '$pigQrSchemePrefix${Uri.encodeComponent(pigQrId)}';

String? pigQrIdFromPayload(String rawPayload) {
  final payload = rawPayload.trim();
  if (payload.isEmpty) return null;

  final lowerPayload = payload.toLowerCase();
  if (lowerPayload.startsWith(pigQrSchemePrefix)) {
    final id = payload.substring(pigQrSchemePrefix.length).trim();
    if (id.isEmpty) return null;
    try {
      return Uri.decodeComponent(id);
    } on FormatException {
      // Older QR labels stored the ID without escaping it.
      return id;
    } on ArgumentError {
      return id;
    }
  }

  return payload;
}
