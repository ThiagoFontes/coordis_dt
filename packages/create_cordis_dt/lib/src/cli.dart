import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'scaffold.dart';

/// Reads a value from the user.
typedef CliPrompt = String Function(String label, String defaultValue);

/// Asks the user for confirmation.
typedef CliConfirm = bool Function(String question, bool defaultValue);

const _defaultProjectName = 'cordis_dt_app';
const _version = '0.9.0';

/// Runs the `create_cordis_dt` command and returns an exit code.
Future<int> runCreateCordisDt(
  List<String> arguments, {
  Directory? workingDirectory,
  StringSink? output,
  StringSink? errorOutput,
  bool? interactive,
  CliPrompt? prompt,
  CliConfirm? confirm,
}) async {
  final out = output ?? stdout;
  final err = errorOutput ?? stderr;
  final cwd = workingDirectory ?? Directory.current;
  final parser = _buildParser();

  ArgResults results;
  try {
    results = parser.parse(arguments);
  } on FormatException catch (error) {
    err.writeln(error.message);
    err.writeln();
    _writeUsage(parser, err);
    return 1;
  }

  if (results.flag('help')) {
    _writeUsage(parser, out);
    return 0;
  }
  if (results.flag('version')) {
    out.writeln('create_cordis_dt $_version');
    return 0;
  }

  final isInteractive = interactive ?? stdin.hasTerminal;
  final yes = results.flag('yes');
  final ask = prompt ?? _stdinPrompt(out);
  final confirmInput = confirm ?? _stdinConfirm(out);

  final String rawName;
  if (results.rest.isNotEmpty) {
    rawName = results.rest.join(' ').trim();
  } else if (yes) {
    rawName = _defaultProjectName;
  } else if (isInteractive) {
    rawName = ask('Project name', _defaultProjectName);
  } else {
    rawName = _defaultProjectName;
  }

  final String name;
  try {
    name = normalizePackageName(rawName);
  } on ScaffoldException catch (error) {
    err.writeln('error: ${error.message}');
    return 1;
  }

  final target = Directory(p.join(cwd.path, name));
  var force = results.flag('force');
  if (!force && _targetNotEmpty(target) && isInteractive && !yes) {
    final remove = confirmInput(
      'The directory ${target.path} already exists. Remove its contents?',
      false,
    );
    if (!remove) {
      out.writeln('Cancelled.');
      return 0;
    }
    force = true;
  }

  try {
    final result = await scaffoldProject(
      ScaffoldOptions(
        directory: target,
        packageName: name,
        force: force,
        git: results.flag('git'),
      ),
    );

    out.writeln(
      'Project ${result.packageName} created at ${result.directory.path}.',
    );

    var install = results.flag('install');
    if (!install && isInteractive && !yes) {
      install = confirmInput('Run dart pub get now?', false);
    }
    if (install) {
      out.writeln('Running dart pub get...');
      await installDependencies(result.directory, output: out);
      out.writeln('Dependencies installed.');
    }

    out.writeln();
    out.writeln('Next steps:');
    out.writeln('  cd ${p.relative(result.directory.path, from: cwd.path)}');
    if (!install) out.writeln('  dart pub get');
    out.writeln('  dart run');
    return 0;
  } on ScaffoldException catch (error) {
    err.writeln('error: ${error.message}');
    return 1;
  } on ProcessException catch (error) {
    err.writeln('error: ${error.message}');
    return 1;
  }
}

ArgParser _buildParser() {
  return ArgParser()
    ..addFlag(
      'force',
      abbr: 'f',
      negatable: false,
      help: 'Replace an existing destination directory.',
    )
    ..addFlag(
      'git',
      abbr: 'g',
      negatable: false,
      help: 'Initialize a git repository in the project.',
    )
    ..addFlag(
      'yes',
      abbr: 'y',
      negatable: false,
      help: 'Accept the defaults and do not prompt.',
    )
    ..addFlag(
      'install',
      help: 'Run dart pub get after creating the project.',
    )
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Show this help.',
    )
    ..addFlag(
      'version',
      negatable: false,
      help: 'Show the version.',
    );
}

void _writeUsage(ArgParser parser, StringSink sink) {
  sink.writeln('Create a new cordis_dt application.');
  sink.writeln();
  sink.writeln('Usage: dart run create_cordis_dt [options] [name]');
  sink.writeln();
  sink.writeln(parser.usage);
}

CliPrompt _stdinPrompt(StringSink out) {
  return (label, defaultValue) {
    out.write('$label [$defaultValue]: ');
    final value = stdin.readLineSync()?.trim();
    return value == null || value.isEmpty ? defaultValue : value;
  };
}

CliConfirm _stdinConfirm(StringSink out) {
  return (question, defaultValue) {
    out.write('$question ${defaultValue ? '[Y/n]' : '[y/N]'} ');
    final value = stdin.readLineSync()?.trim().toLowerCase();
    if (value == null || value.isEmpty) return defaultValue;
    return value == 'y' || value == 'yes';
  };
}

bool _targetNotEmpty(Directory target) {
  final type = FileSystemEntity.typeSync(target.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return false;
  if (type == FileSystemEntityType.directory) {
    return target.listSync().isNotEmpty;
  }
  return true;
}
