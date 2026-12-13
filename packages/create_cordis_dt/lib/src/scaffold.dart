import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'templates.dart';

/// Version used when the sibling packages are not available as paths.
const hostedPackageVersion = '^0.9.0';

final _packageNamePattern = RegExp(r'^[a-z][a-z0-9_]*$');

const _reservedWords = <String>{
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'covariant',
  'default',
  'deferred',
  'do',
  'dynamic',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'final',
  'finally',
  'for',
  'function',
  'get',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'late',
  'library',
  'mixin',
  'new',
  'null',
  'on',
  'operator',
  'part',
  'required',
  'rethrow',
  'return',
  'set',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'typedef',
  'var',
  'void',
  'while',
  'with',
  'yield',
};

const _localPackages = <String>[
  'cordis_dt',
  'cordis_dt_hmr',
  'cordis_dt_include',
  'cordis_dt_loader',
  'cordis_dt_logger_console',
];

/// Error raised when a project cannot be scaffolded.
class ScaffoldException implements Exception {
  /// Creates an exception with a user-facing [message].
  ScaffoldException(this.message);

  /// Description of the problem.
  final String message;

  @override
  String toString() => 'ScaffoldException: $message';
}

/// Options for [scaffoldProject].
class ScaffoldOptions {
  /// Creates scaffold options.
  ScaffoldOptions({
    required this.directory,
    required this.packageName,
    this.description = 'A cordis_dt application.',
    this.force = false,
    this.git = false,
    this.packagesRoot,
  });

  /// Destination directory.
  final Directory directory;

  /// Valid Dart package name used in the generated project.
  final String packageName;

  /// Description written to the generated `pubspec.yaml`.
  final String description;

  /// Whether to remove an existing non-empty destination.
  final bool force;

  /// Whether to run `git init` in the generated project.
  final bool git;

  /// Directory containing the sibling cordis_dt packages.
  ///
  /// When omitted, it is discovered from the running package. If it cannot be
  /// found, the generated project uses hosted version constraints instead of
  /// local paths.
  final String? packagesRoot;
}

/// Result of a successful scaffold.
class ScaffoldResult {
  /// Creates a result.
  ScaffoldResult({
    required this.directory,
    required this.packageName,
    required this.files,
    required this.gitInitialized,
  });

  /// Absolute destination directory.
  final Directory directory;

  /// Package name used by the generated project.
  final String packageName;

  /// Relative paths of the generated files.
  final List<String> files;

  /// Whether a git repository was initialized.
  final bool gitInitialized;
}

/// Normalizes a project name into a valid Dart package name.
String normalizePackageName(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) {
    throw ScaffoldException('Project name cannot be empty.');
  }
  if (trimmed.contains(RegExp(r'[\\/]'))) {
    throw ScaffoldException(
      'Use only a project name, without path separators.',
    );
  }

  var name = trimmed
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  if (name.isEmpty) {
    throw ScaffoldException(
      'Project name must contain letters or numbers.',
    );
  }
  if (!RegExp(r'^[a-z]').hasMatch(name)) {
    name = 'app_$name';
  }
  if (_reservedWords.contains(name)) {
    name = '${name}_app';
  }
  return name;
}

/// Creates a cordis_dt application in [ScaffoldOptions.directory].
Future<ScaffoldResult> scaffoldProject(ScaffoldOptions options) async {
  final target = options.directory.absolute;
  final name = options.packageName;

  if (!_packageNamePattern.hasMatch(name)) {
    throw ScaffoldException(
      '"$name" is not a valid Dart package name.',
    );
  }

  _prepareTarget(target, force: options.force);

  final resolvedTarget = Directory(target.resolveSymbolicLinksSync());
  final packagesRoot = options.packagesRoot ?? await _resolvePackagesRoot();
  final dependencies = _dependencyBlock();
  final overrides = _overrideBlock(resolvedTarget, packagesRoot);

  final files = <String, String>{
    'pubspec.yaml': pubspecTemplate
        .replaceAll('{{name}}', name)
        .replaceAll('{{description}}', _yamlQuote(options.description))
        .replaceAll('{{dependencies}}', dependencies)
        .replaceAll('{{overrides}}', overrides),
    'analysis_options.yaml': analysisOptionsTemplate,
    '.gitignore': gitignoreTemplate,
    'cordis.yaml': cordisConfigTemplate,
    'README.md': readmeTemplate.replaceAll('{{name}}', name),
    'bin/$name.dart': mainTemplate.replaceAll('{{name}}', name),
    'lib/plugins/greeter.dart': greeterTemplate,
    'lib/plugins/audit.dart': auditTemplate,
  };

  for (final entry in files.entries) {
    final file = File(p.join(target.path, entry.key));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(entry.value);
  }

  var gitInitialized = false;
  if (options.git) {
    await _initGit(target);
    gitInitialized = true;
  }

  return ScaffoldResult(
    directory: target,
    packageName: name,
    files: files.keys.toList(growable: false),
    gitInitialized: gitInitialized,
  );
}

/// Runs `dart pub get` in [directory].
Future<void> installDependencies(
  Directory directory, {
  StringSink? output,
}) async {
  final result = await Process.run(
    Platform.resolvedExecutable,
    const ['pub', 'get'],
    workingDirectory: directory.path,
    runInShell: Platform.isWindows,
  );

  if (result.exitCode != 0) {
    throw ScaffoldException(processFailureMessage('dart pub get', result));
  }

  if (output != null) {
    final stdoutText = '${result.stdout}';
    final stderrText = '${result.stderr}';
    if (stdoutText.isNotEmpty) output.write(stdoutText);
    if (stderrText.isNotEmpty) output.write(stderrText);
  }
}

void _prepareTarget(Directory target, {required bool force}) {
  final type = FileSystemEntity.typeSync(target.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    target.createSync(recursive: true);
    return;
  }

  if (type == FileSystemEntityType.directory) {
    if (target.listSync().isEmpty) return;
    if (!force) {
      throw ScaffoldException(
        'Directory ${target.path} is not empty. '
        'Use --force to replace it.',
      );
    }
    target.deleteSync(recursive: true);
  } else {
    if (!force) {
      throw ScaffoldException(
        '${target.path} already exists and is not a directory. '
        'Use --force to replace it.',
      );
    }
    if (type == FileSystemEntityType.link) {
      Link(target.path).deleteSync();
    } else {
      File(target.path).deleteSync();
    }
  }

  target.createSync(recursive: true);
}

String _dependencyBlock() {
  return _localPackages
      .map((dependency) => '  $dependency: $hostedPackageVersion')
      .join('\n');
}

String _overrideBlock(Directory target, String? packagesRoot) {
  if (packagesRoot == null) return '';

  final overrides = _localPackages.map((dependency) {
    final path = p.relative(
      p.join(packagesRoot, dependency),
      from: target.path,
    );
    return '  $dependency:\n    path: ${_yamlQuote(path)}';
  }).join('\n');
  return '\ndependency_overrides:\n$overrides';
}

Future<String?> _resolvePackagesRoot() async {
  final uri = await Isolate.resolvePackageUri(
    Uri.parse('package:create_cordis_dt/create_cordis_dt.dart'),
  );
  if (uri == null || uri.scheme != 'file') return null;

  final source = File.fromUri(uri);
  final packageRoot = source.parent.parent;
  final packagesRoot = packageRoot.parent;
  final corePubspec = File(
    p.join(packagesRoot.path, 'cordis_dt', 'pubspec.yaml'),
  );
  if (!corePubspec.existsSync()) return null;
  return Directory(packagesRoot.path).resolveSymbolicLinksSync();
}

Future<void> _initGit(Directory target) async {
  final result = await Process.run(
    'git',
    const ['init', '--quiet'],
    workingDirectory: target.path,
    runInShell: Platform.isWindows,
  );
  if (result.exitCode != 0) {
    throw ScaffoldException(processFailureMessage('git init', result));
  }
}

/// Builds a user-facing message for a failed process [result].
String processFailureMessage(String command, ProcessResult result) {
  final details = '${result.stderr}${result.stdout}'.trim();
  if (details.isEmpty) {
    return '$command failed with exit code ${result.exitCode}.';
  }
  return '$command failed:\n$details';
}

String _yamlQuote(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n');
  return '"$escaped"';
}
