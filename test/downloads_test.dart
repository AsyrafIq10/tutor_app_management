import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/core/router/app_router.dart';
import 'package:tutor_app_management/core/theme/app_theme.dart';
import 'package:tutor_app_management/data/attendance_repository.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/data/download_store.dart';
import 'package:tutor_app_management/data/firestore/firestore_repositories.dart';
import 'package:tutor_app_management/data/material_repository.dart';
import 'package:tutor_app_management/data/notification_repository.dart';
import 'package:tutor_app_management/data/payment_repository.dart';
import 'package:tutor_app_management/data/progress_repository.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/auth/auth_provider.dart';
import 'package:tutor_app_management/features/notifications/notifications_provider.dart';
import 'package:tutor_app_management/features/materials/downloads_provider.dart';
import 'package:tutor_app_management/models/app_user.dart';
import 'package:tutor_app_management/models/study_material.dart';
import 'package:tutor_app_management/services/auth_service.dart';
import 'package:tutor_app_management/services/network_check.dart';

class _MockAuthService extends Mock implements AuthService {}

class _MockMaterials extends Mock implements MaterialRepository {}

class _MockDb extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockCol extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _FakeNetwork implements NetworkCheck {
  bool online = true;

  @override
  Future<bool> isOnline() async => online;
}

final _now = DateTime(2026, 12, 23, 10);

/// A real 1x1 PNG, so the image viewer can show it.
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    'YPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

StudyMaterial _file(String id, {String name = 'chart.png'}) => StudyMaterial(
      id: id,
      title: 'Tone chart $id',
      kind: StudyMaterial.kindForFile(name)!,
      studentIds: const ['s3'],
      createdAt: _now,
      fileName: name,
      sizeBytes: 100,
      storagePath: 'materials/$id/$name',
    );

void main() {
  setUpAll(() => registerFallbackValue(_file('fallback')));

  group('FileDownloadStore (real files)', () {
    late Directory root;
    setUp(() async => root = await Directory.systemTemp.createTemp('dl_test'));
    tearDown(() async => root.delete(recursive: true));

    List<String> filesOnDisk() => [
          for (final f in root.listSync(recursive: true))
            if (f is File) f.uri.pathSegments.last,
        ];

    test('save, read and remove; still there after a restart', () async {
      final m = _file('m1');
      await FileDownloadStore(() async => root).save('u3', m, _png);

      final restarted = FileDownloadStore(() async => root);
      expect(await restarted.savedIds('u3'), {'m1'});
      expect(await restarted.read('u3', m), _png);
      expect(await restarted.path('u3', m), endsWith('m1.png'));

      await restarted.remove('u3', m);
      expect(await restarted.savedIds('u3'), isEmpty);
      expect(await restarted.read('u3', m), isNull);
      expect(await restarted.path('u3', m), isNull);
      expect(filesOnDisk(), isEmpty);
    });

    test('accounts sharing a phone do not see each other\'s files', () async {
      final store = FileDownloadStore(() async => root);
      await store.save('u3', _file('m1'), _png);
      expect(await store.savedIds('u1'), isEmpty);
      expect(await store.read('u1', _file('m1')), isNull);
    });

    test('TC-55 storage full: clear error and no broken file is kept',
        () async {
      final store = FileDownloadStore(() async => root,
          write: (file, bytes) async {
        await file.writeAsBytes(bytes.sublist(0, 5)); // half written
        throw const FileSystemException(
            'write failed', '', OSError('No space left on device', 28));
      });
      await expectLater(store.save('u3', _file('m1'), _png),
          throwsA(isA<StorageFullException>()));
      expect(filesOnDisk(), isEmpty);
      expect(await store.savedIds('u3'), isEmpty);
    });

    test('other write errors are not called "storage full"', () async {
      final store = FileDownloadStore(() async => root,
          write: (_, _) async => throw const FileSystemException(
              'denied', '', OSError('Permission denied', 13)));
      await expectLater(store.save('u3', _file('m1'), _png),
          throwsA(isA<FileSystemException>()));
    });

    test('a file left half-written when the app closed is cleared', () async {
      final folder = Directory('${root.path}/downloads/u3');
      await folder.create(recursive: true);
      await File('${folder.path}/m9.pdf.part').writeAsBytes([1, 2]);
      final store = FileDownloadStore(() async => root);
      expect(await store.savedIds('u3'), isEmpty);
      expect(filesOnDisk(), isEmpty);
    });
  });

  group('DownloadsProvider', () {
    late _MockMaterials repo;
    late MockDownloadStore store;
    late _FakeNetwork network;
    late DownloadsProvider downloads;

    setUp(() {
      repo = _MockMaterials();
      store = MockDownloadStore();
      network = _FakeNetwork();
      when(() => repo.fileBytes(any())).thenAnswer((_) async => _png);
      downloads = DownloadsProvider(
          owner: 'u3', store: store, materials: repo, network: network);
    });

    test('TC-56 another class\'s material: refused and nothing is saved',
        () async {
      // Storage rules answer "unauthorized" (tested in firestore-tests).
      when(() => repo.fileBytes(any())).thenThrow(FirebaseException(
          plugin: 'firebase_storage', code: 'unauthorized'));
      final other = _file('m7');
      expect(await downloads.download(other), DownloadResult.failed);
      expect(downloads.isSaved(other), isFalse);
      expect(await store.savedIds('u3'), isEmpty);
    });

    test('downloading while offline does not wait for Firebase', () async {
      network.online = false;
      expect(
          await downloads.download(_file('m1')), DownloadResult.offline);
      verifyNever(() => repo.fileBytes(any()));
    });

    test('a saved file opens offline without Firebase', () async {
      final m = _file('m1');
      expect(await downloads.download(m), DownloadResult.saved);
      clearInteractions(repo);
      network.online = false;
      expect(await downloads.bytes(m), _png);
      expect(await downloads.savedPath(m), isNotNull);
      verifyNever(() => repo.fileBytes(any()));
    });

    test('audio: streamed when online, "download needed" when offline',
        () async {
      final m = _file('m2', name: 'drill.mp3');
      expect(await downloads.savedPath(m), isNull);
      network.online = false;
      await expectLater(downloads.savedPath(m),
          throwsA(isA<DownloadNeededException>()));
    });
  });

  group('Student Materials tab', () {
    late MockDownloadStore store;
    late _FakeNetwork network;

    Future<void> pump(WidgetTester tester) async {
      store = MockDownloadStore();
      network = _FakeNetwork();
      final materials = MockMaterialRepository(
        delay: Duration.zero,
        seed: sampleMaterials(_now),
        clock: () => _now,
        readFile: (_) async => Uint8List.fromList(_png),
      );
      await tester.runAsync(() => materials.addFile(
            studentId: 's3',
            title: 'Radicals',
            fileName: 'radicals.png',
            filePath: 'radicals.png',
            sizeBytes: _png.length,
          ));
      final service = _MockAuthService();
      when(service.restoreSession).thenAnswer((_) async => const AppUser(
            uid: 'u3',
            name: 'Aisyah',
            email: 'a@x.com',
            role: UserRole.student,
            studentId: 's3',
          ));
      final auth = AuthProvider(service);
      await auth.init();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          Provider<StudentRepository>.value(
              value: MockStudentRepository(delay: Duration.zero)),
          Provider<ClassRepository>.value(
              value: MockClassRepository(delay: Duration.zero, seed: [])),
          Provider<AttendanceRepository>.value(
              value: MockAttendanceRepository(delay: Duration.zero)),
          Provider<PaymentRepository>.value(
              value: MockPaymentRepository(delay: Duration.zero, seed: [])),
          Provider<ProgressRepository>.value(
              value: MockProgressRepository(delay: Duration.zero, seed: [])),
          Provider<MaterialRepository>.value(value: materials),
          Provider<DownloadStore>.value(value: store),
          Provider<NetworkCheck>.value(value: network),
          ChangeNotifierProvider(
              create: (_) => NotificationsProvider(
                  MockNotificationRepository(delay: Duration.zero), auth)),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: createRouter(auth, clock: () => _now),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text('Materials')));
      await tester.pumpAndSettle();
    }

    Finder inRow(String title, Finder what) => find.descendant(
        of: find.widgetWithText(ListTile, title), matching: what);

    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.text('Radicals'));
      await tester.pumpAndSettle();
    }

    Future<void> back(WidgetTester tester) async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    testWidgets(
        'TC-54 download, open, remove; offline asks for a download; '
        'online it opens again', (tester) async {
      await pump(tester);
      expect(find.text('Downloaded'), findsNothing);

      // Online: download, then open.
      await tester.tap(inRow('Radicals', find.byTooltip('Download')));
      await tester.pumpAndSettle();
      expect(find.text('Downloaded "Radicals"'), findsOneWidget);
      expect(inRow('Radicals', find.text('Downloaded')), findsOneWidget);
      await open(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await back(tester);

      // Airplane mode: the saved copy still opens.
      network.online = false;
      await open(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await back(tester);

      // Online: remove the download.
      network.online = true;
      await tester.tap(inRow('Radicals', find.byTooltip('More')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove download'));
      await tester.pumpAndSettle();
      expect(find.text('Download removed'), findsOneWidget);
      expect(find.text('Downloaded'), findsNothing);

      // Airplane mode: a download is needed.
      network.online = false;
      await open(tester);
      expect(find.text('Download needed'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsNothing);

      // Back online: it opens normally.
      network.online = true;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Download needed'), findsNothing);
      expect(find.byType(InteractiveViewer), findsOneWidget);
    });

    testWidgets('TC-55 storage full shows "Not enough storage"',
        (tester) async {
      await pump(tester);
      store.isFull = true;
      await tester.tap(inRow('Radicals', find.byTooltip('Download')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not enough storage'), findsOneWidget);
      expect(find.text('Downloaded'), findsNothing);
      expect(inRow('Radicals', find.byTooltip('Download')), findsOneWidget);
    });

    testWidgets('YouTube videos have no download button', (tester) async {
      await pump(tester);
      const video = 'Mandarin tones explained';
      expect(find.text(video), findsOneWidget);
      expect(inRow(video, find.byTooltip('Download')), findsNothing);
    });
  });

  test('offline, a class with no attendance does not block the student area',
      () async {
    final db = _MockDb();
    final classes = _MockCol();
    final classDoc = _MockDoc();
    final attendance = _MockCol();
    final record = _MockDoc();
    when(() => db.collection(any())).thenReturn(classes);
    when(() => classes.doc(any())).thenReturn(classDoc);
    when(() => classDoc.collection(any())).thenReturn(attendance);
    when(() => attendance.doc(any())).thenReturn(record);
    void getFails(String code) => when(() => record.get()).thenAnswer(
        (_) async => throw FirebaseException(
            plugin: 'cloud_firestore', code: code));

    final repo = FirestoreAttendanceRepository(db);
    getFails('unavailable');
    expect(await repo.fetchForStudent('s3', ['c1']), isEmpty);
    getFails('permission-denied');
    await expectLater(repo.fetchForStudent('s3', ['c1']),
        throwsA(isA<FirebaseException>()));
  });
}
