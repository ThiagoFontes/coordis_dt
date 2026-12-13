import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_timer/cordis_dt_timer.dart';

Future<void> main() async {
  final root = Context();
  await root.useTimer().whenReady();

  root.timeout(() => print('timeout'), const Duration(milliseconds: 100));
  await root.sleep(const Duration(milliseconds: 200));

  await root.dispose();
}
