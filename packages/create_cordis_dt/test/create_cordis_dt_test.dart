import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:create_cordis_dt/create_cordis_dt.dart';
import 'package:create_cordis_dt/src/scaffold.dart' show processFailureMessage;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('create_cordis_dt_test_');
  });

  tearDown(() async {
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  group('normalizePackageName', () {
    test('normalizes spaces, hyphens and capitalization', () {
      expect(normalizePackageName('my app'), 'my_app');
      expect(normalizePackageName(' My-App '), 'my_app');
      expect(normalizePackageName('my.app'), 'my_app');
    });

    test('prefixes names starting with a number', () {
      expect(normalizePackageName('123 app'), 'app_123_app');
    });

    test('avoids reserved words', () {
      expect(normalizePackageName('class'), 'class_app');
    });

    test('rejects empty names', () {
      expect(
        () => normalizePackageName('   '),
        throwsA(isA<ScaffoldException>()),
      );
      expect(
        () => normalizePackageName('!!!'),
        throwsA(isA<ScaffoldException>()),
      );
    });

    test('rejects path separators', () {
      expect(
        () => normalizePackageName('../app'),
        throwsA(isA<ScaffoldException>()),
      );
    });
  });

  group('scaffoldProject', () {
    test('creates the structure and fills in the package name', () async {
      final target = Directory(p.join(temp.path, 'my_app'));

      final result = await scaffoldProject(
        ScaffoldOptions(directory: target, packageName: 'my_app'),
      );

      expect(result.packageName, 'my_app');
      expect(result.directory.path, target.absolute.path);
      expect(result.gitInitialized, isFalse);
      expect(result.files, hasLength(8));

      for (final path in result.files) {
        expect(File(p.join(target.path, path)).existsSync(), isTrue,
            reason: path);
      }

      final pubspec =
          File(p.join(target.path, 'pubspec.yaml')).readAsStringSync();
      expect(pubspec, contains('name: my_app'));
      expect(pubspec, contains('description: "A cordis_dt application."'));
      expect(pubspec, contains('cordis_dt:'));
      expect(pubspec, contains('cordis_dt_hmr:'));
      expect(pubspec, contains('cordis_dt_include:'));
      expect(pubspec, contains('cordis_dt_loader:'));
      expect(pubspec, contains('cordis_dt_logger_console:'));
      expect(pubspec, contains('dependency_overrides:'));
      expect(pubspec, contains('path:'));

      final resolvedTarget = target.resolveSymbolicLinksSync();
      final paths = RegExp(r'path: "([^"]+)"')
          .allMatches(pubspec)
          .map((match) => match.group(1)!);
      for (final path in paths) {
        expect(
          Directory(p.normalize(p.join(resolvedTarget, path))).existsSync(),
          isTrue,
          reason: path,
        );
      }

      final main =
          File(p.join(target.path, 'bin/my_app.dart')).readAsStringSync();
      expect(main, contains("package:my_app/plugins/greeter.dart"));
      expect(main, contains("package:my_app/plugins/audit.dart"));
      expect(main, contains('autoReload: true'));

      final config =
          File(p.join(target.path, 'cordis.yaml')).readAsStringSync();
      expect(config, contains('plugin: greeter'));
      expect(config, contains('greeting: Hello'));

      final readme = File(p.join(target.path, 'README.md')).readAsStringSync();
      expect(readme, startsWith('# my_app'));
    });

    test('escapes the description in pubspec', () async {
      final target = Directory(p.join(temp.path, 'my_app'));

      await scaffoldProject(
        ScaffoldOptions(
          directory: target,
          packageName: 'my_app',
          description: 'Line "one"\nC:\\tmp',
        ),
      );

      final pubspec =
          File(p.join(target.path, 'pubspec.yaml')).readAsStringSync();
      expect(
        pubspec,
        contains(r'description: "Line \"one\"\nC:\\tmp"'),
      );
    });

    test('accepts an existing empty directory', () async {
      final target = Directory(p.join(temp.path, 'empty'))..createSync();

      await scaffoldProject(
        ScaffoldOptions(directory: target, packageName: 'empty'),
      );

      expect(File(p.join(target.path, 'pubspec.yaml')).existsSync(), isTrue);
    });

    test('rejects a non-empty directory without force', () async {
      final target = Directory(p.join(temp.path, 'my_app'))..createSync();
      final keep = File(p.join(target.path, 'keep.txt'))
        ..writeAsStringSync('preserve');

      await expectLater(
        scaffoldProject(
          ScaffoldOptions(directory: target, packageName: 'my_app'),
        ),
        throwsA(isA<ScaffoldException>()),
      );
      expect(keep.existsSync(), isTrue);
    });

    test('force replaces existing contents', () async {
      final target = Directory(p.join(temp.path, 'my_app'))..createSync();
      final old = File(p.join(target.path, 'old.txt'))
        ..writeAsStringSync('remove');

      await scaffoldProject(
        ScaffoldOptions(
          directory: target,
          packageName: 'my_app',
          force: true,
        ),
      );

      expect(old.existsSync(), isFalse);
      expect(File(p.join(target.path, 'pubspec.yaml')).existsSync(), isTrue);
    });

    test('rejects a file at the destination without force', () async {
      final target = File(p.join(temp.path, 'my_app'))
        ..writeAsStringSync('file');

      await expectLater(
        scaffoldProject(
          ScaffoldOptions(
            directory: Directory(target.path),
            packageName: 'my_app',
          ),
        ),
        throwsA(isA<ScaffoldException>()),
      );
      expect(target.existsSync(), isTrue);
    });

    test('force replaces a file at the destination', () async {
      final target = File(p.join(temp.path, 'my_app'))
        ..writeAsStringSync('file');

      await scaffoldProject(
        ScaffoldOptions(
          directory: Directory(target.path),
          packageName: 'my_app',
          force: true,
        ),
      );

      expect(File(p.join(target.path, 'pubspec.yaml')).existsSync(), isTrue);
    });

    test('force replaces a link without deleting the destination', () async {
      if (Platform.isWindows) return;

      final real = Directory(p.join(temp.path, 'real'))..createSync();
      final keep = File(p.join(real.path, 'keep.txt'))
        ..writeAsStringSync('preserve');
      final link = Link(p.join(temp.path, 'my_app'))..createSync(real.path);

      await scaffoldProject(
        ScaffoldOptions(
          directory: Directory(link.path),
          packageName: 'my_app',
          force: true,
        ),
      );

      expect(keep.existsSync(), isTrue);
      expect(Directory(link.path).existsSync(), isTrue);
      expect(
        File(p.join(link.path, 'pubspec.yaml')).existsSync(),
        isTrue,
      );
    });

    test('initializes git when requested', () async {
      try {
        final check = await Process.run('git', const ['--version']);
        if (check.exitCode != 0) return;
      } on ProcessException {
        return;
      }

      final target = Directory(p.join(temp.path, 'my_app'));
      final result = await scaffoldProject(
        ScaffoldOptions(
          directory: target,
          packageName: 'my_app',
          git: true,
        ),
      );

      expect(result.gitInitialized, isTrue);
      expect(Directory(p.join(target.path, '.git')).existsSync(), isTrue);
    });

    test('installDependencies fails without pubspec', () async {
      final target = Directory(p.join(temp.path, 'empty'))..createSync();

      await expectLater(
        installDependencies(target),
        throwsA(isA<ScaffoldException>()),
      );
    });

    test('ScaffoldException includes the message in toString', () {
      expect(
        ScaffoldException('failed').toString(),
        'ScaffoldException: failed',
      );
    });

    test('formats process failures with and without details', () {
      expect(
        processFailureMessage(
          'dart pub get',
          ProcessResult(0, 1, '', ''),
        ),
        'dart pub get failed with exit code 1.',
      );
      expect(
        processFailureMessage(
          'git init',
          ProcessResult(0, 128, 'stdout', 'stderr'),
        ),
        'git init failed:\nstderrstdout',
      );
    });

    test('validates the package name', () async {
      await expectLater(
        scaffoldProject(
          ScaffoldOptions(
            directory: Directory(p.join(temp.path, 'app')),
            packageName: 'invalid name',
          ),
        ),
        throwsA(isA<ScaffoldException>()),
      );
    });
  });

  group('CLI', () {
    test('creates the project with --yes and normalizes the name', () async {
      final out = StringBuffer();
      final err = StringBuffer();

      final code = await runCreateCordisDt(
        const ['my app', '--yes'],
        workingDirectory: temp,
        interactive: false,
        output: out,
        errorOutput: err,
      );

      expect(code, 0);
      expect(err.toString(), isEmpty);
      expect(Directory(p.join(temp.path, 'my_app')).existsSync(), isTrue);
      expect(out.toString(), contains('Project my_app created'));
      expect(out.toString(), contains('dart pub get'));
    });

    test('installs dependencies with --install', () async {
      final out = StringBuffer();
      final err = StringBuffer();

      final code = await runCreateCordisDt(
        const ['my_app', '--yes', '--install'],
        workingDirectory: temp,
        interactive: false,
        output: out,
        errorOutput: err,
      );

      expect(code, 0, reason: err.toString());
      expect(err.toString(), isEmpty);
      expect(out.toString(), contains('Running dart pub get...'));
      expect(out.toString(), contains('Dependencies installed.'));
      expect(
        File(p.join(temp.path, 'my_app', 'pubspec.lock')).existsSync(),
        isTrue,
      );
    });

    test('uses the default name without arguments and with --yes', () async {
      final code = await runCreateCordisDt(
        const ['--yes'],
        workingDirectory: temp,
        interactive: false,
        output: StringBuffer(),
        errorOutput: StringBuffer(),
      );

      expect(code, 0);
      expect(
        Directory(p.join(temp.path, 'cordis_dt_app')).existsSync(),
        isTrue,
      );
    });

    test('joins separate arguments into a single name', () async {
      final code = await runCreateCordisDt(
        const ['my', 'app', '--yes'],
        workingDirectory: temp,
        interactive: false,
        output: StringBuffer(),
        errorOutput: StringBuffer(),
      );

      expect(code, 0);
      expect(Directory(p.join(temp.path, 'my_app')).existsSync(), isTrue);
    });

    test('prompts for the name and installation in interactive mode', () async {
      final out = StringBuffer();
      var askedName = false;
      var askedInstall = false;

      final code = await runCreateCordisDt(
        const [],
        workingDirectory: temp,
        interactive: true,
        output: out,
        errorOutput: StringBuffer(),
        prompt: (label, defaultValue) {
          askedName = true;
          expect(label, 'Project name');
          expect(defaultValue, 'cordis_dt_app');
          return 'my app';
        },
        confirm: (question, defaultValue) {
          askedInstall = true;
          expect(question, 'Run dart pub get now?');
          expect(defaultValue, isFalse);
          return false;
        },
      );

      expect(code, 0);
      expect(askedName, isTrue);
      expect(askedInstall, isTrue);
      expect(Directory(p.join(temp.path, 'my_app')).existsSync(), isTrue);
    });

    test('asks for confirmation before replacing a directory', () async {
      final target = Directory(p.join(temp.path, 'my_app'))..createSync();
      final old = File(p.join(target.path, 'old.txt'))
        ..writeAsStringSync('remove');
      var confirmations = 0;

      final code = await runCreateCordisDt(
        const ['my_app'],
        workingDirectory: temp,
        interactive: true,
        output: StringBuffer(),
        errorOutput: StringBuffer(),
        prompt: (label, defaultValue) => 'my_app',
        confirm: (question, defaultValue) {
          confirmations++;
          if (confirmations == 1) {
            expect(question, contains('Remove its contents?'));
            return true;
          }
          expect(question, 'Run dart pub get now?');
          return false;
        },
      );

      expect(code, 0);
      expect(confirmations, 2);
      expect(old.existsSync(), isFalse);
      expect(File(p.join(target.path, 'pubspec.yaml')).existsSync(), isTrue);
    });

    test('cancels when replacement is not confirmed', () async {
      final target = Directory(p.join(temp.path, 'my_app'))..createSync();
      final keep = File(p.join(target.path, 'keep.txt'))
        ..writeAsStringSync('preserve');

      final code = await runCreateCordisDt(
        const ['my_app'],
        workingDirectory: temp,
        interactive: true,
        output: StringBuffer(),
        errorOutput: StringBuffer(),
        prompt: (label, defaultValue) => 'my_app',
        confirm: (question, defaultValue) => false,
      );

      expect(code, 0);
      expect(keep.existsSync(), isTrue);
    });

    test('does not replace without --force in non-interactive mode', () async {
      final target = Directory(p.join(temp.path, 'my_app'))..createSync();
      final keep = File(p.join(target.path, 'keep.txt'))
        ..writeAsStringSync('preserve');
      final err = StringBuffer();

      final code = await runCreateCordisDt(
        const ['my_app', '--yes'],
        workingDirectory: temp,
        interactive: false,
        output: StringBuffer(),
        errorOutput: err,
      );

      expect(code, 1);
      expect(err.toString(), contains('--force'));
      expect(keep.existsSync(), isTrue);
    });

    test('replaces with --force', () async {
      final target = Directory(p.join(temp.path, 'my_app'))..createSync();
      final old = File(p.join(target.path, 'old.txt'))
        ..writeAsStringSync('remove');

      final code = await runCreateCordisDt(
        const ['my_app', '--yes', '--force'],
        workingDirectory: temp,
        interactive: false,
        output: StringBuffer(),
        errorOutput: StringBuffer(),
      );

      expect(code, 0);
      expect(old.existsSync(), isFalse);
    });

    test('rejects a name with a path separator', () async {
      final err = StringBuffer();

      final code = await runCreateCordisDt(
        const ['../app', '--yes'],
        workingDirectory: temp,
        interactive: false,
        output: StringBuffer(),
        errorOutput: err,
      );

      expect(code, 1);
      expect(err.toString(), contains('without path separators'));
    });

    test('shows help', () async {
      final out = StringBuffer();

      final code = await runCreateCordisDt(
        const ['--help'],
        output: out,
        errorOutput: StringBuffer(),
      );

      expect(code, 0);
      expect(out.toString(), contains('Usage: dart run create_cordis_dt'));
      expect(out.toString(), contains('--force'));
      expect(out.toString(), contains('[no-]install'));
    });

    test('shows the version', () async {
      final out = StringBuffer();

      final code = await runCreateCordisDt(
        const ['--version'],
        output: out,
        errorOutput: StringBuffer(),
      );

      expect(code, 0);
      expect(out.toString().trim(), 'create_cordis_dt 0.9.1');
    });

    test('rejects unknown options', () async {
      final err = StringBuffer();

      final code = await runCreateCordisDt(
        const ['--unknown'],
        output: StringBuffer(),
        errorOutput: err,
      );

      expect(code, 1);
      expect(err.toString(), contains('unknown'));
      expect(err.toString(), contains('Usage: dart run create_cordis_dt'));
    });

    test('uses the default outputs', () async {
      final code = await runCreateCordisDt(const ['--version']);

      expect(code, 0);
    });

    test('reads name and confirmation from stdin when a terminal is available',
        () async {
      final out = StringBuffer();
      final err = StringBuffer();

      final code = await IOOverrides.runZoned(
        () => runCreateCordisDt(
          const [],
          workingDirectory: temp,
          output: out,
          errorOutput: err,
        ),
        stdin: () => _FakeStdin(['my app', 'n']),
      );

      expect(code, 0, reason: err.toString());
      expect(err.toString(), isEmpty);
      expect(
        Directory(p.join(temp.path, 'my_app')).existsSync(),
        isTrue,
      );
      expect(out.toString(), contains('Project name [cordis_dt_app]:'));
      expect(out.toString(), contains('Run dart pub get now?'));
      expect(out.toString(), isNot(contains('Dependencies installed.')));
    });

    test('reports a failure when initializing git', () async {
      if (Platform.isWindows) return;

      final bin = Directory(p.join(temp.path, 'bin'))..createSync();
      final fakeGit = File(p.join(bin.path, 'git'))
        ..writeAsStringSync('#!/bin/sh\necho "without git" >&2\nexit 128\n');
      await Process.run('chmod', ['+x', fakeGit.path]);

      final result = await _runCli(
        const ['my_app', '--yes', '--git'],
        workingDirectory: temp,
        path: bin.path,
      );

      expect(result.exitCode, 1);
      expect(result.stderr, contains('error: git init failed'));
      expect(result.stderr, contains('without git'));
    });

    test('handles ProcessException when git is missing', () async {
      if (Platform.isWindows) return;

      final emptyBin = Directory(p.join(temp.path, 'empty_bin'))..createSync();

      final result = await _runCli(
        const ['my_app', '--yes', '--git'],
        workingDirectory: temp,
        path: emptyBin.path,
      );

      expect(result.exitCode, 1);
      expect(result.stderr, startsWith('error:'));
    });
  });
}

Future<ProcessResult> _runCli(
  List<String> arguments, {
  required Directory workingDirectory,
  required String path,
}) async {
  final uri = await Isolate.resolvePackageUri(
    Uri.parse('package:create_cordis_dt/create_cordis_dt.dart'),
  );
  final packageRoot = File.fromUri(uri!).parent.parent;
  final executable = p.join(packageRoot.path, 'bin', 'create_cordis_dt.dart');

  return Process.run(
    Platform.resolvedExecutable,
    [executable, ...arguments],
    workingDirectory: workingDirectory.path,
    environment: {'PATH': path},
  );
}

class _FakeStdin extends Stream<List<int>> implements Stdin {
  _FakeStdin(this._lines);

  final List<String?> _lines;
  int _nextLine = 0;

  @override
  bool get hasTerminal => true;

  @override
  String? readLineSync({
    Encoding encoding = systemEncoding,
    bool retainNewlines = false,
  }) {
    if (_nextLine >= _lines.length) return null;
    return _lines[_nextLine++];
  }

  @override
  int readByteSync() => throw UnsupportedError('readByteSync');

  @override
  bool get echoMode => true;

  @override
  set echoMode(bool value) {}

  @override
  bool get echoNewlineMode => false;

  @override
  set echoNewlineMode(bool value) {}

  @override
  bool get lineMode => true;

  @override
  set lineMode(bool value) {}

  @override
  bool get supportsAnsiEscapes => false;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return const Stream<List<int>>.empty().listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}
