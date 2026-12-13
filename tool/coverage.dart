import 'dart:io';

import 'package:path/path.dart' as p;

const _packagesDirectory = 'packages';
const _startMarker = '<!-- coverage:start -->';
const _endMarker = '<!-- coverage:end -->';

/// Runs tests with coverage, writes SVG cards and updates the READMEs.
Future<void> main(List<String> arguments) async {
  if (arguments.contains('--help') || arguments.contains('-h')) {
    stdout.writeln('Usage: dart run tool/coverage.dart');
    return;
  }

  final root = Directory.current.absolute;
  final rootPubspec = File(p.join(root.path, 'pubspec.yaml'));
  final packagesDirectory = Directory(p.join(root.path, _packagesDirectory));
  if (!rootPubspec.existsSync() || !packagesDirectory.existsSync()) {
    stderr.writeln(
      'Execute este script na raiz do workspace cordis_dt.',
    );
    exitCode = 64;
    return;
  }

  try {
    final packages = _discoverPackages(packagesDirectory);
    if (packages.isEmpty) {
      stderr.writeln('No package with tests was found.');
      exitCode = 1;
      return;
    }

    final results = <_PackageCoverage>[];
    for (final package in packages) {
      stdout.writeln('== ${package.name}');
      final result = await _measure(package);
      results.add(result);
      _writeFile(
        File(p.join(package.path, 'coverage', 'coverage.svg')),
        _packageSvg(result),
      );
    }

    final total = _CoverageTotals(
      linesFound: results.fold(0, (sum, result) => sum + result.linesFound),
      linesHit: results.fold(0, (sum, result) => sum + result.linesHit),
    );

    _writeFile(
      File(p.join(root.path, 'coverage', 'coverage.svg')),
      _workspaceSvg(results, total),
    );

    for (final result in results) {
      _updateReadme(
        File(p.join(result.path, 'README.md')),
        imagePath: 'coverage/coverage.svg',
        alt: 'Coverage for ${result.name}',
      );
    }
    _updateReadme(
      File(p.join(root.path, 'README.md')),
      imagePath: 'coverage/coverage.svg',
      alt: 'Workspace coverage',
      insertBefore: const ['## Development', '## License'],
    );

    _printSummary(results, total);
  } on Object catch (error, stack) {
    stderr.writeln('error: $error');
    stderr.writeln(stack);
    exitCode = 1;
  }
}

List<_Package> _discoverPackages(Directory packagesDirectory) {
  final packages = <_Package>[];
  for (final entity in packagesDirectory.listSync().whereType<Directory>()) {
    final pubspec = File(p.join(entity.path, 'pubspec.yaml'));
    final tests = Directory(p.join(entity.path, 'test'));
    if (!pubspec.existsSync() || !tests.existsSync()) continue;

    packages.add(
      _Package(
        name: _packageName(pubspec),
        path: entity.absolute.path,
      ),
    );
  }
  packages.sort((a, b) => a.name.compareTo(b.name));
  return packages;
}

String _packageName(File pubspec) {
  final match = RegExp(
    r'^name:\s*([a-z0-9_]+)',
    multiLine: true,
  ).firstMatch(pubspec.readAsStringSync());
  if (match == null) {
    throw StateError('Could not read the name from ${pubspec.path}.');
  }
  return match.group(1)!;
}

Future<_PackageCoverage> _measure(_Package package) async {
  final rawCoverage = Directory(
    p.join(package.path, '.dart_tool', 'coverage'),
  );
  if (rawCoverage.existsSync()) rawCoverage.deleteSync(recursive: true);

  await _run(
    const ['test', '--coverage=.dart_tool/coverage'],
    workingDirectory: package.path,
  );

  final coverageDirectory = Directory(p.join(package.path, 'coverage'))
    ..createSync(recursive: true);
  final lcov = File(p.join(coverageDirectory.path, 'lcov.info'));

  await _run(
    [
      'run',
      'coverage:format_coverage',
      '--lcov',
      '--in=.dart_tool/coverage',
      '--out=${lcov.path}',
      '--report-on=lib',
    ],
    workingDirectory: package.path,
    quiet: true,
  );

  final totals = _parseLcov(lcov.readAsStringSync());
  if (totals.linesFound == 0) {
    throw StateError('No lib lines were measured in ${package.name}.');
  }

  if (rawCoverage.existsSync()) rawCoverage.deleteSync(recursive: true);

  return _PackageCoverage(
    name: package.name,
    path: package.path,
    linesFound: totals.linesFound,
    linesHit: totals.linesHit,
  );
}

Future<void> _run(
  List<String> arguments, {
  required String workingDirectory,
  bool quiet = false,
}) async {
  final result = await Process.run(
    Platform.resolvedExecutable,
    arguments,
    workingDirectory: workingDirectory,
    runInShell: Platform.isWindows,
  );

  if (!quiet) {
    stdout.write(result.stdout);
    stderr.write(result.stderr);
  }

  if (result.exitCode != 0) {
    if (quiet) {
      stdout.write(result.stdout);
      stderr.write(result.stderr);
    }
    throw StateError(
      'Command failed (${result.exitCode}): '
      'dart ${arguments.join(' ')}',
    );
  }
}

_CoverageTotals _parseLcov(String content) {
  var linesFound = 0;
  var linesHit = 0;

  for (final line in content.split('\n')) {
    if (!line.startsWith('DA:')) continue;
    final parts = line.substring(3).split(',');
    if (parts.length < 2) continue;
    final count = int.tryParse(parts[1]);
    if (count == null) continue;

    linesFound++;
    if (count > 0) linesHit++;
  }

  return _CoverageTotals(linesFound: linesFound, linesHit: linesHit);
}

String _packageSvg(_PackageCoverage coverage) {
  final percent = coverage.percent;
  final color = _colorFor(percent);
  final barWidth = 664 * coverage.fraction;

  return '''<svg xmlns="http://www.w3.org/2000/svg" width="720" height="150" viewBox="0 0 720 150" role="img" aria-label="Coverage for ${_escape(coverage.name)}: ${coverage.label}">
  <rect x="0.5" y="0.5" width="719" height="149" rx="12" fill="#f6f8fa" stroke="#d0d7de"/>
  <text x="28" y="45" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif" font-size="20" font-weight="600" fill="#24292f">${_escape(coverage.name)}</text>
  <text x="692" y="47" text-anchor="end" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif" font-size="30" font-weight="700" fill="$color">${coverage.label}</text>
  <text x="28" y="74" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif" font-size="13" fill="#57606a">${coverage.linesHit} of ${coverage.linesFound} lines covered</text>
  <rect x="28" y="93" width="664" height="14" rx="7" fill="#eaeef2"/>
  <rect x="28" y="93" width="${barWidth.toStringAsFixed(2)}" height="14" rx="7" fill="$color"/>
  <text x="28" y="129" font-family="-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif" font-size="12" fill="#57606a">${coverage.linesFound - coverage.linesHit} lines without coverage</text>
</svg>
''';
}

String _workspaceSvg(
  List<_PackageCoverage> packages,
  _CoverageTotals total,
) {
  final color = _colorFor(total.percent);
  final height = 118 + packages.length * 46 + 20;
  final buffer = StringBuffer()
    ..writeln(
      '<svg xmlns="http://www.w3.org/2000/svg" width="920" height="$height" viewBox="0 0 920 $height" role="img" aria-label="Workspace coverage: ${total.label}">',
    )
    ..writeln(
      '  <rect x="0.5" y="0.5" width="919" height="${height - 1}" rx="12" fill="#f6f8fa" stroke="#d0d7de"/>',
    )
    ..writeln(
      '  <text x="28" y="43" font-family="-apple-system, BlinkMacSystemFont, \'Segoe UI\', Helvetica, Arial, sans-serif" font-size="24" font-weight="700" fill="#24292f">Workspace coverage</text>',
    )
    ..writeln(
      '  <text x="892" y="45" text-anchor="end" font-family="-apple-system, BlinkMacSystemFont, \'Segoe UI\', Helvetica, Arial, sans-serif" font-size="30" font-weight="700" fill="$color">${total.label}</text>',
    )
    ..writeln(
      '  <text x="28" y="72" font-family="-apple-system, BlinkMacSystemFont, \'Segoe UI\', Helvetica, Arial, sans-serif" font-size="13" fill="#57606a">${total.linesHit} of ${total.linesFound} lines covered across ${packages.length} packages</text>',
    )
    ..writeln(
      '  <line x1="28" y1="88" x2="892" y2="88" stroke="#d8dee4"/>',
    );

  for (var index = 0; index < packages.length; index++) {
    final package = packages[index];
    final baseline = 118 + index * 46;
    final barWidth = 540 * package.fraction;
    final rowColor = _colorFor(package.percent);

    buffer
      ..writeln(
        '  <text x="28" y="$baseline" font-family="-apple-system, BlinkMacSystemFont, \'Segoe UI\', Helvetica, Arial, sans-serif" font-size="13" font-weight="600" fill="#24292f">${_escape(package.name)}</text>',
      )
      ..writeln(
        '  <rect x="248" y="${baseline - 11}" width="540" height="12" rx="6" fill="#eaeef2"/>',
      )
      ..writeln(
        '  <rect x="248" y="${baseline - 11}" width="${barWidth.toStringAsFixed(2)}" height="12" rx="6" fill="$rowColor"/>',
      )
      ..writeln(
        '  <text x="892" y="$baseline" text-anchor="end" font-family="-apple-system, BlinkMacSystemFont, \'Segoe UI\', Helvetica, Arial, sans-serif" font-size="13" font-weight="600" fill="$rowColor">${package.label}</text>',
      );
  }

  buffer.writeln('</svg>');
  return buffer.toString();
}

void _updateReadme(
  File file, {
  required String imagePath,
  required String alt,
  List<String> insertBefore = const ['## License'],
}) {
  if (!file.existsSync()) {
    stderr.writeln('README not found: ${file.path}');
    return;
  }

  final content = file.readAsStringSync();
  final block = '$_startMarker\n![$alt]($imagePath)\n$_endMarker';
  final start = content.indexOf(_startMarker);
  final end = content.indexOf(_endMarker);

  if (start != -1 && end > start) {
    file.writeAsStringSync(
      content.replaceRange(start, end + _endMarker.length, block),
    );
    return;
  }

  final section = '## Coverage\n\n$block\n';
  var insertIndex = -1;
  for (final heading in insertBefore) {
    final index = content.indexOf(heading);
    if (index != -1 && (insertIndex == -1 || index < insertIndex)) {
      insertIndex = index;
    }
  }

  if (insertIndex == -1) {
    final separator = content.endsWith('\n') ? '\n' : '\n\n';
    file.writeAsStringSync('$content$separator$section');
    return;
  }

  file.writeAsStringSync(
    content.replaceRange(insertIndex, insertIndex, '$section\n'),
  );
}

void _writeFile(File file, String content) {
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

void _printSummary(
  List<_PackageCoverage> packages,
  _CoverageTotals total,
) {
  stdout.writeln();
  stdout.writeln('Coverage');
  for (final package in packages) {
    stdout.writeln(
      '  ${package.name.padRight(28)} '
      '${package.label.padLeft(7)}  '
      '${package.linesHit}/${package.linesFound}',
    );
  }
  stdout.writeln(
    '  ${'total'.padRight(28)} '
    '${total.label.padLeft(7)}  '
    '${total.linesHit}/${total.linesFound}',
  );
  stdout.writeln();
  stdout.writeln('Imagens geradas em coverage/coverage.svg.');
}

String _escape(String value) {
  return value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

String _colorFor(double percent) {
  if (percent >= 99.5) return '#1a7f37';
  if (percent >= 95) return '#2da44e';
  if (percent >= 90) return '#9a6700';
  if (percent >= 80) return '#bc4c00';
  return '#cf222e';
}

class _Package {
  _Package({required this.name, required this.path});

  final String name;
  final String path;
}

class _CoverageTotals {
  const _CoverageTotals({
    required this.linesFound,
    required this.linesHit,
  });

  final int linesFound;
  final int linesHit;

  double get percent => linesFound == 0 ? 100 : linesHit / linesFound * 100;

  double get fraction => linesFound == 0 ? 1 : linesHit / linesFound;

  String get label => _formatPercent(percent);
}

class _PackageCoverage extends _CoverageTotals {
  const _PackageCoverage({
    required this.name,
    required this.path,
    required super.linesFound,
    required super.linesHit,
  });

  final String name;
  final String path;
}

String _formatPercent(double percent) {
  if (percent >= 99.995) return '100%';
  return '${percent.toStringAsFixed(2)}%';
}
