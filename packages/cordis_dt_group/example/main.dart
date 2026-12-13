import 'package:cordis_dt/cordis_dt.dart';
import 'package:cordis_dt_group/cordis_dt_group.dart';

class GreeterPlugin extends Plugin {
  @override
  String get name => 'greeter';

  @override
  void apply(Context ctx) {
    ctx.logger('greeter').info('group loaded');
  }
}

Future<void> main() async {
  final root = Context();
  final group = root.group([
    GroupEntry(plugin: GreeterPlugin(), id: 'greeter'),
  ]);

  await group.whenReady();
  await group.dispose();
  await root.dispose();
}
