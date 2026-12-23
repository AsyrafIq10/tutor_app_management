import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/data/material_repository.dart';
import 'package:tutor_app_management/models/progress_entry.dart';
import 'package:tutor_app_management/models/study_material.dart';

void main() {
  group('FR-13 material upload rules', () {
    // The limit is 20 MB in the app and in storage.rules.
    const mb = 1024 * 1024;

    Future<StudyMaterial> upload(String fileName, int sizeBytes) =>
        MockMaterialRepository(
          delay: Duration.zero,
          seed: [],
          readFile: (_) async => Uint8List(0),
        ).addFile(
          studentId: 's1',
          title: 'Notes',
          fileName: fileName,
          filePath: fileName,
          sizeBytes: sizeBytes,
        );

    test('TC-22 unsupported file types (.exe, .json) are rejected', () async {
      for (final name in ['setup.exe', 'data.json', 'noext']) {
        expect(StudyMaterial.kindForFile(name), isNull, reason: name);
        await expectLater(upload(name, mb), throwsArgumentError, reason: name);
      }
      // The file picker does not offer them either.
      expect(StudyMaterial.allowedExtensions, isNot(contains('exe')));
      expect(StudyMaterial.allowedExtensions, isNot(contains('json')));
    });

    test('TC-50 file just over the limit (20.1 MB) is rejected', () async {
      await expectLater(
          upload('notes.pdf', (20.1 * mb).round()), throwsArgumentError);
      await expectLater(upload('notes.pdf', 20 * mb + 1), throwsArgumentError);
    });

    test('TC-51 file at the limit (20.0 MB) is accepted', () async {
      final saved = await upload('notes.pdf', 20 * mb);
      expect(saved.sizeBytes, 20 * mb);
      expect(StudyMaterial.sizeLabel(saved.sizeBytes), '20.0 MB');
    });
  });

  group('FR-15 progress notes', () {
    test('TC-53 an empty note is rejected', () {
      expect(Validators.progressNote(''), 'Write a progress note');
      expect(Validators.progressNote('   '), isNotNull);
      expect(Validators.progressNote('Tones improving'), isNull);
    });

    test('timeline shows one student\'s notes in lesson order', () {
      ProgressEntry e(String id, String student, int day) => ProgressEntry(
            id: id,
            studentId: student,
            lessonDate: DateTime(2026, 12, day),
            note: 'note $id',
            createdAt: DateTime(2026, 12, day, 18),
          );
      final timeline = ProgressEntry.timeline(
        [e('3', 's1', 14), e('1', 's1', 2), e('x', 's2', 5), e('2', 's1', 9)],
        studentId: 's1',
      );
      expect(timeline.map((p) => p.id), ['1', '2', '3']);
    });
  });
}
