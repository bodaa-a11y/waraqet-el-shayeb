import 'dart:convert';

/// Represents an audio track stored locally on the player's own device.
///
/// Only permitted file references and display metadata live on-device via
/// SharedPreferences. File bytes or paths are NEVER uploaded to Supabase.
class LocalMusicTrack {
  const LocalMusicTrack({
    required this.id,
    required this.title,
    required this.filePath,
    required this.extension,
    required this.addedAtMs,
    this.isAccessible = true,
  });

  final String id;
  final String title;
  final String filePath;
  final String extension;
  final int addedAtMs;
  final bool isAccessible;

  static const Set<String> supportedExtensions = {'mp3', 'aac', 'm4a', 'wav'};

  static bool isSupportedExtension(String ext) =>
      supportedExtensions.contains(ext.trim().toLowerCase().replaceFirst('.', ''));

  static String extractExtension(String pathOrName) {
    final clean = pathOrName.trim();
    final dot = clean.lastIndexOf('.');
    if (dot < 0 || dot == clean.length - 1) return '';
    return clean.substring(dot + 1).toLowerCase();
  }

  static String deriveTitle(String filePath, {String? fallbackName}) {
    final source = (fallbackName != null && fallbackName.trim().isNotEmpty)
        ? fallbackName.trim()
        : filePath.trim();
    final normalized = source.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    final base = slash >= 0 ? normalized.substring(slash + 1) : normalized;
    final dot = base.lastIndexOf('.');
    final stripped = dot > 0 ? base.substring(0, dot) : base;
    return stripped.isEmpty ? 'ملف صوتي' : stripped;
  }

  LocalMusicTrack copyWith({bool? isAccessible}) => LocalMusicTrack(
        id: id,
        title: title,
        filePath: filePath,
        extension: extension,
        addedAtMs: addedAtMs,
        isAccessible: isAccessible ?? this.isAccessible,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'filePath': filePath,
        'extension': extension,
        'addedAtMs': addedAtMs,
      };

  static LocalMusicTrack? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final filePath = map['filePath']?.toString().trim() ?? '';
    final ext = (map['extension']?.toString() ?? extractExtension(filePath))
        .trim()
        .toLowerCase();
    if (filePath.isEmpty || !isSupportedExtension(ext)) return null;
    final id = map['id']?.toString().trim() ?? filePath;
    final title =
        map['title']?.toString().trim() ?? deriveTitle(filePath);
    return LocalMusicTrack(
      id: id,
      title: title,
      filePath: filePath,
      extension: ext,
      addedAtMs: (map['addedAtMs'] as num?)?.toInt() ?? 0,
      isAccessible: true,
    );
  }

  static String encodePlaylist(List<LocalMusicTrack> tracks) =>
      jsonEncode(tracks.map((t) => t.toJson()).toList(growable: false));

  static List<LocalMusicTrack> decodePlaylist(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return const [];
      return decoded
          .map(LocalMusicTrack.fromJson)
          .whereType<LocalMusicTrack>()
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }
}
