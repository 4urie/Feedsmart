const pigQrSchemePrefix = 'feedsmart://pig/';

String pigQrPayload(String pigQrId) => '$pigQrSchemePrefix$pigQrId';

String? pigQrIdFromPayload(String rawPayload) {
  final payload = rawPayload.trim();
  if (payload.isEmpty) return null;

  final lowerPayload = payload.toLowerCase();
  if (lowerPayload.startsWith(pigQrSchemePrefix)) {
    final id = payload.substring(pigQrSchemePrefix.length).trim();
    return id.isEmpty ? null : Uri.decodeComponent(id);
  }

  return payload;
}
