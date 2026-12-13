# create_cordis_dt

Scaffold a new [`cordis_dt`](https://pub.dev/packages/cordis_dt) application.

It creates a Dart project with `Context`, `LoaderPlugin`, `IncludePlugin`, HMR,
a console logger and two example plugins.

## Installation

```sh
dart pub global activate create_cordis_dt
create_cordis_dt my_app
```

Inside the monorepo, run it from the workspace root instead:

```sh
dart run create_cordis_dt my_app
```

The name is normalized to a valid Dart package name: `my app`, `my-app` and
`My.App` become `my_app`.

Without arguments, the CLI prompts for a name. To accept the defaults without
questions:

```sh
create_cordis_dt --yes
```

## Options

| Option | Description |
| --- | --- |
| `-f`, `--force` | Replaces an existing destination directory |
| `-g`, `--git` | Runs `git init` in the generated project |
| `-y`, `--yes` | Accepts the defaults without prompting |
| `--install` | Runs `dart pub get` after creating the project |
| `-h`, `--help` | Shows help |
| `--version` | Shows the version |

Without `--yes`, the CLI asks whether to replace an existing directory and
whether to run `dart pub get`.

## Generated structure

```text
my_app/
├── analysis_options.yaml
├── bin/my_app.dart
├── cordis.yaml
├── lib/plugins/audit.dart
├── lib/plugins/greeter.dart
├── pubspec.yaml
├── README.md
└── .gitignore
```

`cordis.yaml` is loaded by `cordis_dt_include` with `autoReload: true`. Changes
to that file reload the plugins; changes to Dart code require restarting the
process, since Dart cannot swap code at runtime.

## Local dependencies

When the package is used inside the monorepo, the generated project uses
`dependency_overrides` with `path:` for sibling packages, while keeping the
published versions in the direct dependencies:

```yaml
dependencies:
  cordis_dt: ^0.9.1

dependency_overrides:
  cordis_dt:
    path: ../cordis_dt/packages/cordis_dt
```

Outside the monorepo, the scaffold uses only the published versions
(`^0.9.1`).

## Development

```sh
dart test
```

From the workspace root:

```sh
dart run create_cordis_dt my_app --yes
```

## Coverage

<!-- coverage:start -->
![create_cordis_dt coverage](coverage/coverage.svg)
<!-- coverage:end -->

## License

MIT. See [LICENSE](LICENSE).

The original Cordis copyright notice is preserved in the license file.
