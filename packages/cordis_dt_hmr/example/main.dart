import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_hmr/cordis_dt_hmr.dart';

Future<void> main() async {
  final root = Context();
  await root.useHmr().whenReady();

  final dispose = root.watchFile('lib', (paths) {
    print('changed: $paths');
  });
  await root.hmr.notify(['lib/main.dart']);

  dispose();
  await root.dispose();
}
