import 'dart:io';
import 'dart:typed_data';

import '../models/study_material.dart';

/// The phone has no space left for the file (TC-55).
class StorageFullException implements Exception {
  const StorageFullException();
}

/// Materials saved on this phone for offline use (NFR-SUS-01). Each account
/// ([owner] = its uid) has its own files, so students who share a phone do
/// not see each other's downloads.
abstract class DownloadStore {
  /// Ids of the materials saved for [owner]. Call once at start: it also
  /// clears files left half-written if the app was closed while saving.
  Future<Set<String>> savedIds(String owner);

  /// Saves the whole file or nothing. Throws [StorageFullException].
  Future<void> save(String owner, StudyMaterial material, Uint8List bytes);

  /// The saved file's path, or null if it is not saved.
  Future<String?> path(String owner, StudyMaterial material);

  /// The saved file's bytes, or null if it is not saved.
  Future<Uint8List?> read(String owner, StudyMaterial material);

  Future<void> remove(String owner, StudyMaterial material);
}

/// Files in the app's private folder: {root}/downloads/{uid}/{id}.{ext}
class FileDownloadStore implements DownloadStore {
  FileDownloadStore(
    this._root, {
    Future<void> Function(File file, Uint8List bytes)? write,
  }) : _write = write ??
            ((file, bytes) async => file.writeAsBytes(bytes, flush: true));

  final Future<Directory> Function() _root;
  final Future<void> Function(File file, Uint8List bytes) _write;

  static const _partial = '.part';

  /// "No space left" on Android/Linux (28) and Windows (112).
  static const _noSpaceCodes = {28, 112};

  Future<Directory> _folder(String owner) async =>
      Directory('${(await _root()).path}/downloads/$owner');

  Future<File> _file(String owner, StudyMaterial m) async {
    final dot = m.fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : m.fileName.substring(dot).toLowerCase();
    return File('${(await _folder(owner)).path}/${m.id}$ext');
  }

  @override
  Future<Set<String>> savedIds(String owner) async {
    final folder = await _folder(owner);
    if (!await folder.exists()) return {};
    final ids = <String>{};
    await for (final f in folder.list()) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      if (name.endsWith(_partial)) {
        await f.delete();
      } else {
        ids.add(name.split('.').first);
      }
    }
    return ids;
  }

  @override
  Future<void> save(
      String owner, StudyMaterial material, Uint8List bytes) async {
    final file = await _file(owner, material);
    // Write to a ".part" file first, so a broken file never looks saved.
    final part = File('${file.path}$_partial');
    try {
      await file.parent.create(recursive: true);
      await _write(part, bytes);
      await part.rename(file.path);
    } on FileSystemException catch (e) {
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // savedIds() clears it at the next start.
      }
      if (_noSpaceCodes.contains(e.osError?.errorCode)) {
        throw const StorageFullException();
      }
      rethrow;
    }
  }

  @override
  Future<String?> path(String owner, StudyMaterial material) async {
    final file = await _file(owner, material);
    return await file.exists() ? file.path : null;
  }

  @override
  Future<Uint8List?> read(String owner, StudyMaterial material) async {
    final file = await _file(owner, material);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> remove(String owner, StudyMaterial material) async {
    final file = await _file(owner, material);
    if (await file.exists()) await file.delete();
  }
}

/// In-memory version for tests and the mock app.
class MockDownloadStore implements DownloadStore {
  final Map<String, Map<String, Uint8List>> _files = {};

  /// Set to true to act like a phone with no space left.
  bool isFull = false;

  @override
  Future<Set<String>> savedIds(String owner) async =>
      {...?_files[owner]?.keys};

  @override
  Future<void> save(
      String owner, StudyMaterial material, Uint8List bytes) async {
    if (isFull) throw const StorageFullException();
    (_files[owner] ??= {})[material.id] = bytes;
  }

  @override
  Future<String?> path(String owner, StudyMaterial material) async =>
      _files[owner]?[material.id] == null ? null : 'memory/${material.id}';

  @override
  Future<Uint8List?> read(String owner, StudyMaterial material) async =>
      _files[owner]?[material.id];

  @override
  Future<void> remove(String owner, StudyMaterial material) async {
    _files[owner]?.remove(material.id);
  }
}
