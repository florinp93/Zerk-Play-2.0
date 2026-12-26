import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final tizen = args.contains('--tizen');
  final defines = [for (final a in args) if (a.startsWith('-D')) a];
  final dir = tizen ? 'build_tizen' : 'build';
  final out = Directory(dir);
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync();
  final compile = await Process.run(Platform.resolvedExecutable, [
    'compile',
    'js',
    '-O2',
    '--no-source-maps',
    ...defines,
    '-o',
    '$dir/main.dart.js',
    'web/main.dart',
  ]);
  stdout.write(compile.stdout);
  stderr.write(compile.stderr);
  if (compile.exitCode != 0) exit(compile.exitCode);
  File('$dir/main.dart.js.deps').deleteSync();
  final flutterRoot = await _flutterRoot();
  final copies = {
    if (tizen) ...{
      'tizen/index.html': 'build/index.html',
      'tizen/config.xml': 'build/config.xml',
      'tizen/icon.png': 'build/icon.png',
    } else
      'web/index.html': 'build/index.html',
    'web/app.css': 'build/app.css',
    'web/loader.js': 'build/loader.js',
    'web/logo.svg': 'build/logo.svg',
    'web/privacy/en.json': 'build/privacy/en.json',
    'web/privacy/ro.json': 'build/privacy/ro.json',
    '$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf': 'build/fonts/MaterialIcons-Regular.otf',
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) '../assets/fonts/inter/Inter-$w.ttf': 'build/fonts/Inter-$w.ttf',
    for (final s in ['move', 'select', 'back', 'bump', 'error']) '../assets/sounds/$s.wav': 'build/assets/assets/sounds/$s.wav',
  };
  for (final e in copies.entries) {
    final target = File(e.value.replaceFirst('build/', '$dir/'));
    target.parent.createSync(recursive: true);
    File(e.key).copySync(target.path);
  }
  final brands = Directory('../assets/brands');
  for (final f in brands.listSync().whereType<File>()) {
    final target = File('$dir/assets/assets/brands/${f.uri.pathSegments.last}');
    target.parent.createSync(recursive: true);
    f.copySync(target.path);
  }
  final packages = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map;
  final intl = (packages['packages'] as List).cast<Map>().firstWhere((p) => p['name'] == 'intl');
  final dates = Directory.fromUri(Uri.parse('${intl['rootUri']}/lib/src/data/dates/'));
  for (final locale in ['en', 'ro', 'fr', 'de', 'es', 'pl', 'zh']) {
    for (final kind in ['symbols', 'patterns']) {
      final target = File('$dir/intl/$kind/$locale.json');
      target.parent.createSync(recursive: true);
      File('${dates.path}$kind/$locale.json').copySync(target.path);
    }
  }
  final acorn = File('node_modules/acorn/bin/acorn');
  if (acorn.existsSync()) {
    final check = await Process.run('node', [acorn.path, '--ecma2017', '--silent', '$dir/main.dart.js']);
    if (check.exitCode != 0) {
      stderr.write('main.dart.js does not parse as ES2017 (Chrome 63):\n${check.stderr}${check.stdout}');
      exit(1);
    }
    stdout.writeln('ES2017 parse check passed.');
  } else {
    stdout.writeln('Skipped the ES2017 check (run npm install in tv/ to enable it).');
  }
  stdout.writeln('main.dart.js: ${File('$dir/main.dart.js').lengthSync()} bytes');
  if (tizen) stdout.writeln('Tizen app folder: $dir (package and sign it with the Tizen CLI: tizen package -t wgt -s <profile> -- $dir)');
}

Future<String> _flutterRoot() async {
  final fromEnv = Platform.environment['FLUTTER_ROOT'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  final dart = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  if (Directory('$dart/bin/cache/artifacts/material_fonts').existsSync()) return dart;
  final which = await Process.run(Platform.isWindows ? 'where' : 'which', ['flutter'], runInShell: true);
  final flutter = '${which.stdout}'.split(RegExp(r'\r?\n')).firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  return File(flutter.trim()).parent.parent.path;
}
