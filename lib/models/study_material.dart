import 'package:intl/intl.dart';

/// FR-13: what a learning material is.
enum MaterialKind {
  pdf('PDF'),
  image('Image'),
  audio('Audio'),
  youtube('YouTube');

  const MaterialKind(this.label);
  final String label;
}

/// FR-13 / FR-14: one learning material shared with students. Files live in
/// Firebase Storage at [storagePath]; YouTube videos only keep their link.
/// Stored as materials/{id}.
class StudyMaterial {
  const StudyMaterial({
    required this.id,
    required this.title,
    required this.kind,
    required this.studentIds,
    required this.createdAt,
    this.fileName = '',
    this.sizeBytes = 0,
    this.contentType = '',
    this.storagePath = '',
    this.youtubeUrl = '',
  });

  final String id;
  final String title;
  final MaterialKind kind;

  /// Students who can see it (FR-14, TC-52).
  final List<String> studentIds;
  final DateTime createdAt;

  // Files only.
  final String fileName;
  final int sizeBytes;
  final String contentType;
  final String storagePath;

  // YouTube only.
  final String youtubeUrl;

  bool get isFile => kind != MaterialKind.youtube;

  /// Largest file the tutor may upload (also checked by storage.rules).
  static const maxBytes = 20 * 1024 * 1024;

  /// "PDF · 1.2 MB · Shared 12 Oct" or "YouTube · Shared 12 Oct".
  String get subtitle => [
        kind.label,
        if (isFile) sizeLabel(sizeBytes),
        'Shared ${DateFormat('d MMM', 'en_US').format(createdAt)}',
      ].join(' · ');

  /// The YouTube video id, or null.
  String? get youtubeId => youtubeIdFrom(youtubeUrl);

  StudyMaterial copyWith({String? id, String? storagePath}) => StudyMaterial(
        id: id ?? this.id,
        title: title,
        kind: kind,
        studentIds: studentIds,
        createdAt: createdAt,
        fileName: fileName,
        sizeBytes: sizeBytes,
        contentType: contentType,
        storagePath: storagePath ?? this.storagePath,
        youtubeUrl: youtubeUrl,
      );

  /// What kind a file is, from its name; null if not allowed.
  static MaterialKind? kindForFile(String fileName) =>
      switch (_extension(fileName)) {
        'pdf' => MaterialKind.pdf,
        'jpg' || 'jpeg' || 'png' || 'webp' || 'gif' => MaterialKind.image,
        'mp3' || 'm4a' || 'aac' || 'wav' || 'ogg' => MaterialKind.audio,
        _ => null,
      };

  /// The content type saved with the file in Storage.
  static String contentTypeFor(String fileName) =>
      switch (_extension(fileName)) {
        'pdf' => 'application/pdf',
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        'mp3' => 'audio/mpeg',
        'm4a' => 'audio/mp4',
        'aac' => 'audio/aac',
        'wav' => 'audio/wav',
        'ogg' => 'audio/ogg',
        _ => 'application/octet-stream',
      };

  /// Extensions for the file picker.
  static const allowedExtensions = [
    'pdf', 'jpg', 'jpeg', 'png', 'webp', 'gif', //
    'mp3', 'm4a', 'aac', 'wav', 'ogg',
  ];

  static String _extension(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  }

  /// "840 KB", "1.2 MB".
  static String sizeLabel(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).ceil()} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

  /// Reads the video id from youtube.com/watch?v=, youtu.be/, /shorts/,
  /// /embed/ or /live/ links. Null if it is not a YouTube video link.
  static String? youtubeIdFrom(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      return null;
    }
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
    String? id;
    if (host == 'youtu.be') {
      id = uri.pathSegments.isEmpty ? null : uri.pathSegments.first;
    } else if (host == 'youtube.com') {
      final seg = uri.pathSegments;
      if (seg.length == 1 && seg.first == 'watch') {
        id = uri.queryParameters['v'];
      } else if (seg.length >= 2 &&
          const {'shorts', 'embed', 'live'}.contains(seg.first)) {
        id = seg[1];
      }
    }
    return id != null && _idPattern.hasMatch(id) ? id : null;
  }
}
