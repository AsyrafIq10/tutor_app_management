// Prints the test coverage summary for the STD and fails if it is too low.
//
// Run after `flutter test --coverage`:
//   dart run tool/coverage_check.dart
//
// STD targets (M3): business logic >= 60%, overall >= 30%.
// ignore_for_file: avoid_print
import 'dart:io';

/// Folders that hold business logic (rules, models, repositories, providers).
bool isBusinessLogic(String path) =>
    path.startsWith('lib/models/') ||
    path.startsWith('lib/data/') ||
    path.startsWith('lib/core/utils/') ||
    path.endsWith('_provider.dart') ||
    path.endsWith('ai_request.dart') ||
    path == 'lib/core/router/app_router.dart';

/// Generated or platform files that tests cannot reach.
bool isExcluded(String path) =>
    path == 'lib/firebase_options.dart' || path == 'lib/main.dart';

const businessTarget = 60.0;
const overallTarget = 30.0;

void main(List<String> args) {
  final file = File(args.isNotEmpty ? args.first : 'coverage/lcov.info');
  if (!file.existsSync()) {
    stderr.writeln('${file.path} not found. Run: flutter test --coverage');
    exit(2);
  }

  final perFile = <String, (int found, int hit)>{};
  String? current;
  var found = 0, hit = 0;
  for (final line in file.readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      current = line.substring(3).replaceAll('\\', '/');
      final lib = current.indexOf('lib/');
      if (lib > 0) current = current.substring(lib);
      found = 0;
      hit = 0;
    } else if (line.startsWith('DA:')) {
      found++;
      if (!line.endsWith(',0')) hit++;
    } else if (line == 'end_of_record' && current != null) {
      if (!isExcluded(current)) perFile[current] = (found, hit);
      current = null;
    }
  }

  double pct(Iterable<(int, int)> rows) {
    final f = rows.fold<int>(0, (s, r) => s + r.$1);
    final h = rows.fold<int>(0, (s, r) => s + r.$2);
    return f == 0 ? 0 : h * 100 / f;
  }

  final business = [
    for (final e in perFile.entries)
      if (isBusinessLogic(e.key)) e.value,
  ];
  final overall = pct(perFile.values);
  final logic = pct(business);

  print('File coverage:');
  final names = perFile.keys.toList()..sort();
  for (final name in names) {
    final (f, h) = perFile[name]!;
    final p = f == 0 ? 0 : h * 100 / f;
    print('  ${p.toStringAsFixed(1).padLeft(5)}%  $name');
  }
  print('');
  print('Business logic: ${logic.toStringAsFixed(1)}% (target $businessTarget%)');
  print('Overall:        ${overall.toStringAsFixed(1)}% (target $overallTarget%)');

  if (logic < businessTarget || overall < overallTarget) {
    stderr.writeln('Coverage is below the STD target.');
    exit(1);
  }
}
