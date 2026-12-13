/// Scaffolds new cordis_dt applications.
library;

export 'src/cli.dart' show CliConfirm, CliPrompt, runCreateCordisDt;
export 'src/scaffold.dart'
    show
        ScaffoldException,
        ScaffoldOptions,
        ScaffoldResult,
        installDependencies,
        normalizePackageName,
        scaffoldProject;
