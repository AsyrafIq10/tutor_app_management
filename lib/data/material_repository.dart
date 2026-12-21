import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../models/study_material.dart';
import 'firestore/firestore_repositories.dart';

/// FR-13 / FR-14 learning materials. Screens depend only on this interface.
abstract class MaterialRepository {
  /// One student's materials, newest first.
  Future<List<StudyMaterial>> fetchForStudent(String studentId);

  /// Uploads the file at [filePath] and shares it with [studentId].
  /// [onProgress] gets 0.0 to 1.0 while uploading.
  Future<StudyMaterial> addFile({
    required String studentId,
    required String title,
    required String fileName,
    required String filePath,
    required int sizeBytes,
    void Function(double progress)? onProgress,
  });

  /// Shares a YouTube video link with [studentId].
  Future<StudyMaterial> addYoutube({
    required String studentId,
    required String title,
    required String url,
  });

  /// Deletes the material and its file.
  Future<void> delete(StudyMaterial material);

  /// The file's bytes (PDFs and images are shown from memory).
  Future<Uint8List> fileBytes(StudyMaterial material);

  /// A link the audio player can stream from.
  Future<String> fileUrl(StudyMaterial material);
}

/// In-memory version for tests and the mock app. Files are kept in memory.
class MockMaterialRepository implements MaterialRepository {
  MockMaterialRepository({
    this.delay = const Duration(milliseconds: 300),
    List<StudyMaterial>? seed,
    DateTime Function()? clock,
    Future<Uint8List> Function(String path)? readFile,
  })  : _items = [...(seed ?? sampleMaterials(DateTime.now()))],
        _clock = clock ?? DateTime.now,
        _readFile = readFile ?? ((path) => File(path).readAsBytes());

  final Duration delay;
  final List<StudyMaterial> _items;
  final DateTime Function() _clock;
  final Future<Uint8List> Function(String path) _readFile;
  final Map<String, Uint8List> _files = {};
  int _nextId = 100;

  @override
  Future<List<StudyMaterial>> fetchForStudent(String studentId) async {
    await Future<void>.delayed(delay);
    return [
      for (final m in _items)
        if (m.studentIds.contains(studentId)) m,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<StudyMaterial> addFile({
    required String studentId,
    required String title,
    required String fileName,
    required String filePath,
    required int sizeBytes,
    void Function(double progress)? onProgress,
  }) async {
    final kind = StudyMaterial.kindForFile(fileName);
    if (kind == null) throw ArgumentError('File type not allowed');
    if (sizeBytes > StudyMaterial.maxBytes) {
      throw ArgumentError('File too large');
    }
    onProgress?.call(0);
    final bytes = await _readFile(filePath);
    await Future<void>.delayed(delay);
    onProgress?.call(1);
    final id = 'm${_nextId++}';
    final m = StudyMaterial(
      id: id,
      title: title,
      kind: kind,
      studentIds: [studentId],
      createdAt: _clock(),
      fileName: fileName,
      sizeBytes: sizeBytes,
      contentType: StudyMaterial.contentTypeFor(fileName),
      storagePath: 'materials/$id/$fileName',
    );
    _files[m.storagePath] = bytes;
    _items.add(m);
    return m;
  }

  @override
  Future<StudyMaterial> addYoutube({
    required String studentId,
    required String title,
    required String url,
  }) async {
    if (StudyMaterial.youtubeIdFrom(url) == null) {
      throw ArgumentError('Not a YouTube link');
    }
    await Future<void>.delayed(delay);
    final m = StudyMaterial(
      id: 'm${_nextId++}',
      title: title,
      kind: MaterialKind.youtube,
      studentIds: [studentId],
      createdAt: _clock(),
      youtubeUrl: url.trim(),
    );
    _items.add(m);
    return m;
  }

  @override
  Future<void> delete(StudyMaterial material) async {
    await Future<void>.delayed(delay);
    _items.removeWhere((m) => m.id == material.id);
    _files.remove(material.storagePath);
  }

  @override
  Future<Uint8List> fileBytes(StudyMaterial material) async {
    await Future<void>.delayed(delay);
    final bytes = _files[material.storagePath];
    if (bytes == null) throw StateError('No file in the mock data');
    return bytes;
  }

  @override
  Future<String> fileUrl(StudyMaterial material) async =>
      throw StateError('No file in the mock data');
}

/// Sample materials for Daniel (s1) and Aisyah (s3). The mock has no real
/// files for them, so opening one shows "Could not open this file".
List<StudyMaterial> sampleMaterials(DateTime now) {
  StudyMaterial f(String id, String student, int daysAgo, String title,
          String fileName, int kb) =>
      StudyMaterial(
        id: id,
        title: title,
        kind: StudyMaterial.kindForFile(fileName)!,
        studentIds: [student],
        createdAt: now.subtract(Duration(days: daysAgo)),
        fileName: fileName,
        sizeBytes: kb * 1024,
        contentType: StudyMaterial.contentTypeFor(fileName),
        storagePath: 'materials/$id/$fileName',
      );
  return [
    f('m1', 's1', 2, 'Pinyin Tone Chart', 'Pinyin Tone Chart.pdf', 1229),
    f('m2', 's1', 6, 'HSK 1 Vocabulary List', 'HSK 1 Vocabulary List.pdf', 840),
    f('m3', 's1', 9, 'Greetings Audio Drill', 'Greetings Audio Drill.mp3', 3482),
    f('m4', 's3', 4, 'Tone chart', 'tone-chart.png', 310),
    StudyMaterial(
      id: 'm5',
      title: 'Mandarin tones explained',
      kind: MaterialKind.youtube,
      studentIds: const ['s3'],
      createdAt: now.subtract(const Duration(days: 1)),
      youtubeUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    ),
  ];
}

/// materials/{id} in Firestore; files in Storage at materials/{id}/{name}.
/// firestore.rules and storage.rules let only the tutor add and delete,
/// and a student read only materials shared with them.
class FirestoreMaterialRepository implements MaterialRepository {
  FirestoreMaterialRepository(
    this._db,
    this._storage, {
    DateTime Function()? clock,
    this.writeWait = defaultWriteWait,
  }) : _clock = clock ?? DateTime.now;

  final FirebaseFirestore _db;
  final FirebaseStorage _storage;
  final DateTime Function() _clock;
  final Duration writeWait;

  static const collection = 'materials';

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(collection);

  static Map<String, dynamic> toMap(StudyMaterial m) => {
        'title': m.title,
        'kind': m.kind.name,
        'studentIds': m.studentIds,
        'createdAt': Timestamp.fromDate(m.createdAt),
        if (m.isFile) ...{
          'fileName': m.fileName,
          'sizeBytes': m.sizeBytes,
          'contentType': m.contentType,
          'storagePath': m.storagePath,
        } else
          'youtubeUrl': m.youtubeUrl,
      };

  static StudyMaterial? fromMap(String id, Map<String, dynamic> d) {
    final kind = MaterialKind.values.asNameMap()[d['kind']];
    if (kind == null) return null;
    final created = d['createdAt'];
    return StudyMaterial(
      id: id,
      title: d['title'] as String? ?? '',
      kind: kind,
      studentIds: [
        for (final s in (d['studentIds'] as List? ?? const []))
          if (s is String) s,
      ],
      createdAt: created is Timestamp ? created.toDate() : DateTime(2026),
      fileName: d['fileName'] as String? ?? '',
      sizeBytes: (d['sizeBytes'] as num?)?.toInt() ?? 0,
      contentType: d['contentType'] as String? ?? '',
      storagePath: d['storagePath'] as String? ?? '',
      youtubeUrl: d['youtubeUrl'] as String? ?? '',
    );
  }

  /// array-contains on studentIds only, so a student may run it and no
  /// composite index is needed; sorted here.
  @override
  Future<List<StudyMaterial>> fetchForStudent(String studentId) async {
    final snap =
        await _col.where('studentIds', arrayContains: studentId).get();
    return [
      for (final d in snap.docs) ?fromMap(d.id, d.data()),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<StudyMaterial> addFile({
    required String studentId,
    required String title,
    required String fileName,
    required String filePath,
    required int sizeBytes,
    void Function(double progress)? onProgress,
  }) async {
    final kind = StudyMaterial.kindForFile(fileName);
    if (kind == null) throw ArgumentError('File type not allowed');
    if (sizeBytes > StudyMaterial.maxBytes) {
      throw ArgumentError('File too large');
    }
    final ref = _col.doc();
    final material = StudyMaterial(
      id: ref.id,
      title: title,
      kind: kind,
      studentIds: [studentId],
      createdAt: _clock(),
      fileName: fileName,
      sizeBytes: sizeBytes,
      contentType: StudyMaterial.contentTypeFor(fileName),
      storagePath: '$collection/${ref.id}/$fileName',
    );

    // 1. Upload the file (an upload needs the internet, so no offline queue).
    final file = _storage.ref(material.storagePath);
    final task = file.putFile(
      File(filePath),
      SettableMetadata(contentType: material.contentType),
    );
    final sub = task.snapshotEvents.listen((s) {
      if (s.totalBytes > 0) onProgress?.call(s.bytesTransferred / s.totalBytes);
    });
    try {
      await task;
    } finally {
      await sub.cancel();
    }

    // 2. Save the entry; if that fails, remove the uploaded file again.
    try {
      await writeOrQueue(ref.set(toMap(material)), writeWait);
    } catch (_) {
      await file.delete().catchError((_) {});
      rethrow;
    }
    return material;
  }

  @override
  Future<StudyMaterial> addYoutube({
    required String studentId,
    required String title,
    required String url,
  }) async {
    if (StudyMaterial.youtubeIdFrom(url) == null) {
      throw ArgumentError('Not a YouTube link');
    }
    final ref = _col.doc();
    final material = StudyMaterial(
      id: ref.id,
      title: title,
      kind: MaterialKind.youtube,
      studentIds: [studentId],
      createdAt: _clock(),
      youtubeUrl: url.trim(),
    );
    await writeOrQueue(ref.set(toMap(material)), writeWait);
    return material;
  }

  @override
  Future<void> delete(StudyMaterial material) async {
    if (material.isFile && material.storagePath.isNotEmpty) {
      try {
        await _storage.ref(material.storagePath).delete();
      } on FirebaseException catch (e) {
        // Already gone is fine; anything else stops the delete.
        if (e.code != 'object-not-found') rethrow;
      }
    }
    await writeOrQueue(_col.doc(material.id).delete(), writeWait);
  }

  @override
  Future<Uint8List> fileBytes(StudyMaterial material) async {
    final data = await _storage
        .ref(material.storagePath)
        .getData(StudyMaterial.maxBytes);
    if (data == null) throw StateError('Empty file');
    return data;
  }

  @override
  Future<String> fileUrl(StudyMaterial material) =>
      _storage.ref(material.storagePath).getDownloadURL();
}
