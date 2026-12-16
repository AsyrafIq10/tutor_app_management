import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/models/learning_material.dart';
import 'package:tutor_app_management/models/progress_entry.dart';

const _mb = MaterialRules.bytesPerMb;

void main() {
  group('FR-13 material upload rules', () {
    test('TC-22 unsupported file type (.exe) is rejected', () {
      expect(
        MaterialRules.validate(fileName: 'setup.exe', sizeBytes: 2 * _mb),
        'This file type is not supported',
      );
    });

    test('TC-50 file just over the limit (30.1 MB) is rejected', () {
      expect(
        MaterialRules.validate(
            fileName: 'notes.pdf', sizeBytes: (30.1 * _mb).round()),
        isNotNull,
      );
    });

    test('TC-51 file at the limit (30.0 MB) is accepted', () {
      expect(
        MaterialRules.validate(fileName: 'notes.pdf', sizeBytes: 30 * _mb),
        isNull,
      );
    });

    test('file type check ignores upper case; empty files are rejected', () {
      expect(
          MaterialRules.validate(fileName: 'HSK1.PDF', sizeBytes: _mb), isNull);
      expect(
          MaterialRules.validate(fileName: 'noext', sizeBytes: _mb), isNotNull);
      expect(MaterialRules.validate(fileName: 'a.pdf', sizeBytes: 0), isNotNull);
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
