import 'dart:typed_data';

/// Byte signatures, never remote URLs or user supplied MIME strings, select
/// the media decoder. Playlist formats that reference other files are excluded.
String? cardMediaMime(Uint8List bytes) {
  if (bytes.length < 12) return null;
  final head = String.fromCharCodes(bytes, 0, 12);
  if (head.startsWith('OggS')) return 'audio/ogg';
  if (head.startsWith('fLaC')) return 'audio/flac';
  if (head.startsWith('RIFF') && head.endsWith('WAVE')) return 'audio/wav';
  if (head.startsWith('ID3') || bytes[0] == 255 && bytes[1] & 0xfe == 0xfa) {
    return 'audio/mpeg';
  }
  if (bytes[0] == 255 && bytes[1] & 0xf6 == 0xf0) return 'audio/aac';
  if (head.substring(4, 8) == 'ftyp') {
    final kind = head.substring(8);
    if (kind.startsWith('M4A') || kind.startsWith('M4B')) return 'audio/mp4';
    if (const {
      'isom',
      'iso2',
      'iso5',
      'iso6',
      'mp41',
      'mp42',
      'avc1',
      'M4V ',
      'qt  ',
      'dash',
    }.contains(kind)) {
      return 'video/mp4';
    }
  }
  if (bytes[0] == 0x1a &&
      bytes[1] == 0x45 &&
      bytes[2] == 0xdf &&
      bytes[3] == 0xa3) {
    return 'video/webm';
  }
  return null;
}

/// A reference registered by the current character, resolved only on play.
class RisuMedia {
  final String name;
  final bool video;
  final String? path;
  final Future<Uint8List?> Function() read;
  const RisuMedia(
    this.name, {
    required this.video,
    this.path,
    required this.read,
  });
}
