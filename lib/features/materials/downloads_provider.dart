import 'package:flutter/foundation.dart';

import '../../data/download_store.dart';
import '../../data/material_repository.dart';
import '../../models/study_material.dart';
import '../../services/network_check.dart';

enum DownloadResult { saved, offline, storageFull, failed }

/// Opening a file that is not saved on the phone while offline.
class DownloadNeededException implements Exception {
  const DownloadNeededException();
}

/// The student's offline downloads (FR-14, NFR-SUS-01): save, remove, and
/// open the saved copy when there is one.
class DownloadsProvider extends ChangeNotifier {
  DownloadsProvider({
    required this.owner,
    required this._store,
    required this._materials,
    required this._network,
  }) {
    _ready = _load();
  }

  /// The signed-in account's uid.
  final String owner;
  final DownloadStore _store;
  final MaterialRepository _materials;
  final NetworkCheck _network;

  late final Future<void> _ready;
  Set<String> _saved = {};
  final Set<String> _busy = {};
  bool _disposed = false;

  bool isSaved(StudyMaterial m) => _saved.contains(m.id);
  bool isDownloading(StudyMaterial m) => _busy.contains(m.id);

  Future<void> _load() async {
    try {
      _saved = await _store.savedIds(owner);
    } catch (_) {
      _saved = {}; // Files can still be opened online.
    }
    _notify();
  }

  Future<DownloadResult> download(StudyMaterial m) async {
    if (!_busy.add(m.id)) return DownloadResult.failed; // already running
    _notify();
    try {
      await _ready;
      if (!await _network.isOnline()) return DownloadResult.offline;
      // Storage rules refuse files that are not shared with this student,
      // so nothing is written for them (TC-56).
      final bytes = await _materials.fileBytes(m);
      await _store.save(owner, m, bytes);
      _saved.add(m.id);
      return DownloadResult.saved;
    } on StorageFullException {
      return DownloadResult.storageFull;
    } catch (_) {
      return DownloadResult.failed;
    } finally {
      _busy.remove(m.id);
      _notify();
    }
  }

  /// Deletes only the copy on this phone. False if it could not.
  Future<bool> remove(StudyMaterial m) async {
    try {
      await _store.remove(owner, m);
    } catch (_) {
      return false;
    }
    _saved.remove(m.id);
    _notify();
    return true;
  }

  /// The saved copy, or the file from the internet.
  Future<Uint8List> bytes(StudyMaterial m) async {
    final saved = await _store.read(owner, m);
    if (saved != null) return saved;
    await _needOnline();
    return _materials.fileBytes(m);
  }

  /// Audio: the saved file's path, or null to stream it instead.
  Future<String?> savedPath(StudyMaterial m) async {
    final path = await _store.path(owner, m);
    if (path == null) await _needOnline();
    return path;
  }

  Future<void> _needOnline() async {
    if (!await _network.isOnline()) throw const DownloadNeededException();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
