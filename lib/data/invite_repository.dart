import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/invite.dart';
import '../models/student.dart';
import 'firestore/firestore_repositories.dart';

/// Tutor side of FR-02 invite codes. (The student uses a code through
/// AuthService.redeemInvite, because that also creates their login.)
abstract class InviteRepository {
  /// Makes a new code for [student], valid for [Invite.validFor].
  /// Any earlier unused code for the student is cancelled.
  Future<Invite> create(Student student);

  /// The newest code for [studentId] that can still be used, or null.
  Future<Invite?> activeFor(String studentId);

  /// True when some account is already linked to [studentId].
  Future<bool> hasLogin(String studentId);

  /// Cancels a code so it can no longer be used.
  Future<void> cancel(String code);
}

/// In-memory version for tests and the mock app.
class MockInviteRepository implements InviteRepository {
  MockInviteRepository({
    this.delay = const Duration(milliseconds: 300),
    DateTime Function()? clock,
    Set<String>? linkedStudentIds,
  })  : _clock = clock ?? DateTime.now,
        _linked = {...?linkedStudentIds};

  final Duration delay;
  final DateTime Function() _clock;
  final Set<String> _linked;
  final Map<String, Invite> _invites = {};

  @override
  Future<Invite> create(Student student) async {
    await Future<void>.delayed(delay);
    _invites.removeWhere((_, i) => i.studentId == student.id && !i.used);
    final now = _clock();
    final invite = Invite(
      code: Invite.generateCode(),
      studentId: student.id,
      studentName: student.name,
      createdAt: now,
      expiresAt: now.add(Invite.validFor),
    );
    _invites[invite.code] = invite;
    return invite;
  }

  @override
  Future<Invite?> activeFor(String studentId) async {
    await Future<void>.delayed(delay);
    final now = _clock();
    final usable = _invites.values
        .where((i) => i.studentId == studentId && i.isUsable(now))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return usable.isEmpty ? null : usable.first;
  }

  @override
  Future<bool> hasLogin(String studentId) async {
    await Future<void>.delayed(delay);
    return _linked.contains(studentId);
  }

  @override
  Future<void> cancel(String code) async {
    await Future<void>.delayed(delay);
    _invites.remove(code);
  }
}

/// invites/{code}: studentId, studentName, createdAt, expiresAt, used,
/// usedBy, usedAt. The rules let only the tutor create, list and cancel.
class FirestoreInviteRepository implements InviteRepository {
  FirestoreInviteRepository(this._db,
      {DateTime Function()? clock, this.writeWait = defaultWriteWait})
      : _clock = clock ?? DateTime.now;

  final FirebaseFirestore _db;
  final DateTime Function() _clock;
  final Duration writeWait;

  static const collection = 'invites';

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(collection);

  static Map<String, dynamic> toMap(Invite i) => {
        'studentId': i.studentId,
        'studentName': i.studentName,
        'createdAt': Timestamp.fromDate(i.createdAt),
        'expiresAt': Timestamp.fromDate(i.expiresAt),
        'used': i.used,
        'usedBy': i.usedBy,
      };

  static Invite fromMap(String code, Map<String, dynamic> d) {
    DateTime date(Object? v) =>
        v is Timestamp ? v.toDate() : DateTime.fromMillisecondsSinceEpoch(0);
    return Invite(
      code: code,
      studentId: d['studentId'] as String? ?? '',
      studentName: d['studentName'] as String? ?? '',
      createdAt: date(d['createdAt']),
      expiresAt: date(d['expiresAt']),
      used: d['used'] as bool? ?? false,
      usedBy: d['usedBy'] as String?,
    );
  }

  Future<List<Invite>> _forStudent(String studentId) async {
    final snap = await _col.where('studentId', isEqualTo: studentId).get();
    return [for (final d in snap.docs) fromMap(d.id, d.data())];
  }

  @override
  Future<Invite> create(Student student) async {
    final old = await _forStudent(student.id);
    final now = _clock();
    final invite = Invite(
      code: Invite.generateCode(),
      studentId: student.id,
      studentName: student.name,
      createdAt: now,
      expiresAt: now.add(Invite.validFor),
    );
    final batch = _db.batch();
    for (final o in old.where((o) => !o.used)) {
      batch.delete(_col.doc(o.code));
    }
    batch.set(_col.doc(invite.code), toMap(invite));
    await writeOrQueue(batch.commit(), writeWait);
    return invite;
  }

  @override
  Future<Invite?> activeFor(String studentId) async {
    final now = _clock();
    final usable = (await _forStudent(studentId))
        .where((i) => i.isUsable(now))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return usable.isEmpty ? null : usable.first;
  }

  /// The tutor may read users documents (see firestore.rules).
  @override
  Future<bool> hasLogin(String studentId) async {
    final snap = await _db
        .collection('users')
        .where('studentId', isEqualTo: studentId)
        .limit(1)
        .get();
    return snap.docs.isNotEmpty;
  }

  @override
  Future<void> cancel(String code) =>
      writeOrQueue(_col.doc(code).delete(), writeWait);
}
