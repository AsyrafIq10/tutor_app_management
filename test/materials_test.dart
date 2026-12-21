import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/theme/app_theme.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/data/invite_repository.dart';
import 'package:tutor_app_management/data/material_repository.dart';
import 'package:tutor_app_management/data/payment_repository.dart';
import 'package:tutor_app_management/data/progress_repository.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/materials/materials_section.dart';
import 'package:tutor_app_management/features/tutor/payments/payments_provider.dart';
import 'package:tutor_app_management/features/tutor/students/student_profile_screen.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/models/study_material.dart';

class _MockStorage extends Mock implements FirebaseStorage {}

final _now = DateTime(2026, 12, 22, 10);

void main() {
  group('StudyMaterial (FR-13)', () {
    test('file kind and content type come from the file name', () {
      expect(StudyMaterial.kindForFile('Tone Chart.PDF'), MaterialKind.pdf);
      expect(StudyMaterial.kindForFile('photo.jpeg'), MaterialKind.image);
      expect(StudyMaterial.kindForFile('drill.m4a'), MaterialKind.audio);
      expect(StudyMaterial.kindForFile('worksheet.docx'), isNull);
      expect(StudyMaterial.kindForFile('noextension'), isNull);
      expect(StudyMaterial.contentTypeFor('a.mp3'), 'audio/mpeg');
      expect(StudyMaterial.contentTypeFor('a.pdf'), 'application/pdf');
      expect(StudyMaterial.contentTypeFor('a.png'), 'image/png');
    });

    test('sizes read like the design', () {
      expect(StudyMaterial.sizeLabel(840 * 1024), '840 KB');
      expect(StudyMaterial.sizeLabel(1258291), '1.2 MB');
      expect(StudyMaterial.sizeLabel(10), '1 KB');
    });

    test('YouTube links: common forms work, other sites do not', () {
      const id = 'dQw4w9WgXcQ';
      for (final url in [
        'https://www.youtube.com/watch?v=$id',
        'https://youtube.com/watch?v=$id&t=30s',
        'https://m.youtube.com/watch?v=$id',
        'https://youtu.be/$id',
        'https://youtu.be/$id?si=abc',
        'https://www.youtube.com/shorts/$id',
        'https://www.youtube.com/embed/$id',
      ]) {
        expect(StudyMaterial.youtubeIdFrom(url), id, reason: url);
      }
      for (final url in [
        'https://vimeo.com/123',
        'https://www.youtube.com/',
        'https://youtube.com/watch?v=short',
        'youtube.com/watch?v=$id', // no https
        'not a link',
      ]) {
        expect(StudyMaterial.youtubeIdFrom(url), isNull, reason: url);
      }
    });

    test('subtitle: "PDF · 1.2 MB · Shared 12 Oct"', () {
      final m = StudyMaterial(
        id: 'm1',
        title: 'Tone chart',
        kind: MaterialKind.pdf,
        studentIds: const ['s1'],
        createdAt: DateTime(2026, 10, 12),
        sizeBytes: 1258291,
      );
      expect(m.subtitle, 'PDF · 1.2 MB · Shared 12 Oct');
      final v = StudyMaterial(
        id: 'm2',
        title: 'Video',
        kind: MaterialKind.youtube,
        studentIds: const ['s1'],
        createdAt: DateTime(2026, 10, 5),
      );
      expect(v.subtitle, 'YouTube · Shared 5 Oct');
    });

    test('validators for the material sheets and student email', () {
      expect(Validators.materialTitle(' '), 'Enter a title');
      expect(Validators.youtubeUrl(''), 'Paste the YouTube link');
      expect(Validators.youtubeUrl('https://vimeo.com/1'),
          contains('YouTube video link'));
      expect(Validators.youtubeUrl('https://youtu.be/dQw4w9WgXcQ'), isNull);
      expect(Validators.optionalEmail(''), isNull);
      expect(Validators.optionalEmail('daniel@'), isNotNull);
      expect(Validators.optionalEmail('daniel.lim@example.com'), isNull);
    });
  });

  group('Material repositories', () {
    test('mock: add a file and a link, newest first, delete', () async {
      final repo = MockMaterialRepository(
        delay: Duration.zero,
        seed: [],
        clock: () => _now,
        readFile: (_) async => Uint8List.fromList([1, 2, 3]),
      );
      final progress = <double>[];
      final file = await repo.addFile(
        studentId: 's1',
        title: 'Tone chart',
        fileName: 'chart.pdf',
        filePath: '/tmp/chart.pdf',
        sizeBytes: 3,
        onProgress: progress.add,
      );
      expect(progress.last, 1);
      expect(file.storagePath, 'materials/${file.id}/chart.pdf');
      expect(await repo.fileBytes(file), [1, 2, 3]);

      await expectLater(
        repo.addYoutube(studentId: 's1', title: 'x', url: 'https://vimeo.com/1'),
        throwsArgumentError,
      );
      await expectLater(
        repo.addFile(
            studentId: 's1',
            title: 'big',
            fileName: 'big.pdf',
            filePath: '/x',
            sizeBytes: StudyMaterial.maxBytes + 1),
        throwsArgumentError,
      );
      expect((await repo.fetchForStudent('s1')).length, 1);
      expect(await repo.fetchForStudent('s2'), isEmpty);

      await repo.delete(file);
      expect(await repo.fetchForStudent('s1'), isEmpty);
    });

    test('Firestore: YouTube entry round trip, only for that student',
        () async {
      final db = FakeFirebaseFirestore();
      final repo =
          FirestoreMaterialRepository(db, _MockStorage(), clock: () => _now);
      final saved = await repo.addYoutube(
          studentId: 's3',
          title: 'Tones video',
          url: ' https://youtu.be/dQw4w9WgXcQ ');
      final doc = await db.collection('materials').doc(saved.id).get();
      expect(doc.data(), {
        'title': 'Tones video',
        'kind': 'youtube',
        'studentIds': ['s3'],
        'createdAt': isNotNull,
        'youtubeUrl': 'https://youtu.be/dQw4w9WgXcQ',
      });
      final list = await repo.fetchForStudent('s3');
      expect(list.single.youtubeId, 'dQw4w9WgXcQ');
      expect(await repo.fetchForStudent('s1'), isEmpty);

      await repo.delete(list.single); // no file, so Storage is not touched
      expect(await repo.fetchForStudent('s3'), isEmpty);
    });

    test('Firestore mapper keeps file details; unknown kinds are skipped',
        () {
      final m = StudyMaterial(
        id: 'm1',
        title: 'Drill',
        kind: MaterialKind.audio,
        studentIds: const ['s1'],
        createdAt: _now,
        fileName: 'drill.mp3',
        sizeBytes: 3482,
        contentType: 'audio/mpeg',
        storagePath: 'materials/m1/drill.mp3',
      );
      final back = FirestoreMaterialRepository.fromMap(
          'm1', FirestoreMaterialRepository.toMap(m))!;
      expect(back.kind, MaterialKind.audio);
      expect(back.storagePath, 'materials/m1/drill.mp3');
      expect(back.sizeBytes, 3482);
      expect(back.createdAt, _now);
      expect(FirestoreMaterialRepository.fromMap('x', {'kind': 'docx'}),
          isNull);
    });
  });

  group('Student profile with tabs', () {
    late MockMaterialRepository materials;

    Future<void> pump(WidgetTester tester,
        {String id = 's1',
        ProfileTab tab = ProfileTab.info,
        Future<PickedFile?> Function()? picker}) async {
      final studentRepo = MockStudentRepository(delay: Duration.zero);
      materials = MockMaterialRepository(
        delay: Duration.zero,
        seed: sampleMaterials(_now),
        clock: () => _now,
        readFile: (_) async => Uint8List.fromList([1, 2, 3]),
      );
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => StudentsProvider(studentRepo)),
          ChangeNotifierProvider(
            create: (_) => PaymentsProvider(
                MockPaymentRepository(delay: Duration.zero), studentRepo,
                clock: () => _now),
          ),
          Provider<ProgressRepository>.value(
              value: MockProgressRepository(
                  delay: Duration.zero, seed: sampleProgress(_now))),
          Provider<MaterialRepository>.value(value: materials),
          Provider<InviteRepository>.value(
              value: MockInviteRepository(delay: Duration.zero)),
        ],
        child: MaterialApp(
          theme: AppTheme.light, // the real theme catches layout bugs
          home: picker == null
              ? StudentProfileScreen(studentId: id, initialTab: tab)
              : StudentProfileScreen(
                  studentId: id, initialTab: tab, pickFile: picker),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> openTab(WidgetTester tester, String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
    }

    testWidgets('header and the four tabs', (tester) async {
      await pump(tester);
      expect(find.text('Daniel Lim'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Call Daniel'), findsOneWidget);
      // Info tab.
      expect(find.text('Contact number'), findsOneWidget);
      expect(find.text('012-345 6789'), findsOneWidget);
      expect(find.text('HSK 2'), findsOneWidget);

      await openTab(tester, 'Progress');
      expect(find.text('Add entry'), findsOneWidget);
      expect(find.text('Listening quiz'), findsOneWidget);

      await openTab(tester, 'Payments');
      expect(find.text('Total paid this year'), findsOneWidget);
      expect(find.text('RM 240 a month · due on the 10th'), findsOneWidget);

      await openTab(tester, 'Materials');
      expect(find.text('Files'), findsOneWidget);
      // The Upload button sits next to "Files" on screen, not pushed off.
      final upload = tester.getRect(find.text('Upload'));
      final files = tester.getRect(find.text('Files'));
      expect(upload.right, lessThanOrEqualTo(800));
      expect((upload.center.dy - files.center.dy).abs(), lessThan(10));
      expect(files.width, greaterThan(files.height)); // horizontal text
      expect(find.text('Pinyin Tone Chart'), findsOneWidget);
      expect(find.text('Tone chart'), findsNothing); // Aisyah's
    });

    testWidgets('Edit student is in the ⋮ menu', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Edit student'), findsOneWidget);
    });

    testWidgets('upload a PDF: title from the file name, then listed',
        (tester) async {
      await pump(tester,
          picker: () async =>
              (name: 'Numbers worksheet.pdf', path: '/tmp/n.pdf', size: 3));
      await openTab(tester, 'Materials');
      await tester.tap(find.text('Upload'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload a file'));
      await tester.pumpAndSettle();
      expect(find.text('Upload for Daniel Lim'), findsOneWidget);
      expect(find.text('Numbers worksheet'), findsOneWidget); // title field
      await tester.tap(find.widgetWithText(FilledButton, 'Upload').last);
      await tester.pumpAndSettle();
      expect(find.text('Uploaded "Numbers worksheet"'), findsOneWidget);
      expect(find.text('PDF · 1 KB · Shared 22 Dec'), findsOneWidget);
    });

    testWidgets('files that are too big or the wrong type are refused',
        (tester) async {
      await pump(tester,
          picker: () async => (
                name: 'lecture.pdf',
                path: '/tmp/l.pdf',
                size: StudyMaterial.maxBytes + 1
              ));
      await openTab(tester, 'Materials');
      await tester.tap(find.text('Upload'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload a file'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The limit is 20 MB'), findsOneWidget);
      expect(find.text('Upload for Daniel Lim'), findsNothing);
    });

    testWidgets('add a YouTube link: other sites are refused',
        (tester) async {
      await pump(tester, tab: ProfileTab.materials);
      await tester.tap(find.text('Upload'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a YouTube link'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Tones video');
      await tester.enterText(fields.at(1), 'https://vimeo.com/1');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Use a YouTube video link'), findsOneWidget);
      await tester.enterText(fields.at(1), 'https://youtu.be/dQw4w9WgXcQ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Tones video'), findsOneWidget);
      expect(find.text('YouTube · Shared 22 Dec'), findsOneWidget);
    });

    testWidgets('delete asks first, then removes it', (tester) async {
      await pump(tester, tab: ProfileTab.materials);
      await tester.longPress(find.text('Pinyin Tone Chart'));
      await tester.pumpAndSettle();
      expect(find.text('Delete "Pinyin Tone Chart"?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Material deleted'), findsOneWidget);
      expect(find.text('Pinyin Tone Chart'), findsNothing);
      final left = await tester.runAsync(() => materials.fetchForStudent('s1'));
      expect(left!.length, 2);
    });

    testWidgets('a file that cannot be loaded shows "Could not open"',
        (tester) async {
      await pump(tester, tab: ProfileTab.materials);
      await tester.tap(find.text('Pinyin Tone Chart')); // mock has no file
      await tester.pumpAndSettle();
      expect(find.text('Could not open this file'), findsOneWidget);
    });
  });
}
