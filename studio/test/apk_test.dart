import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lua_player/lua_app.dart';
import 'package:lua_studio/apk/apk_builder.dart';
import 'package:lua_studio/apk/axml.dart';
import 'package:lua_studio/apk/signer.dart';
import 'package:lua_studio/apk/zip.dart';
import 'package:lua_studio/templates.dart';

/// The template built by tool/build_player.sh; the end-to-end tests skip
/// without it.
final template = File('assets/player/lua_player.apk');

/// apksigner and aapt2 from the Android SDK, if installed.
String? _buildTool(String name) {
  final sdk =
      Platform.environment['ANDROID_HOME'] ??
      '${Platform.environment['HOME']}/Library/Android/sdk';
  final tools = Directory('$sdk/build-tools');
  if (!tools.existsSync()) return null;
  final versions = tools.listSync().whereType<Directory>().toList()
    ..sort((a, b) => b.path.compareTo(a.path));
  for (final version in versions) {
    final tool = File('${version.path}/$name');
    if (tool.existsSync()) return tool.path;
  }
  return null;
}

void main() {
  // A small key keeps the tests fast; the app uses 2048 bits.
  final key = RsaKey.generate(bits: 1024, random: Random(1));
  final certificate = key.selfSignedCertificate('Test');

  test('RSA signatures verify with the public key', () {
    final signature = key.signSha256([1, 2, 3]);
    final m = BigInt.parse(
      signature.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      radix: 16,
    ).modPow(key.e, key.n);
    final em = m.toRadixString(16);
    // 0x0001ff...ff00 || DigestInfo || SHA-256
    expect(em.startsWith('1ffff'), isTrue);
    expect(em.endsWith(sha256.convert([1, 2, 3]).toString()), isTrue);
    expect(RsaKey.fromJson(key.toJson()).n, key.n);
  });

  test('ZIP entries survive a round trip, stored data aligned', () {
    final entries = [
      ZipEntry.file('a.txt', 'hello hello hello'.codeUnits),
      ZipEntry.file('lib/x.so', List.filled(100, 7), store: true),
      ZipEntry.file('resources.arsc', [1, 2, 3], store: true),
    ];
    final bytes = writeZip(entries).toBytes();
    final read = readZip(bytes);
    expect(read.map((e) => e.name), ['a.txt', 'lib/x.so', 'resources.arsc']);
    expect(String.fromCharCodes(read[0].content()), 'hello hello hello');
    expect(read[1].content(), List.filled(100, 7));
    expect(_offsetOf(bytes, read[1].data) % 16384, 0);
    expect(_offsetOf(bytes, read[2].data) % 4, 0);
  });

  group('with the lua_player template', () {
    final skip = template.existsSync()
        ? null
        : 'run tool/build_player.sh to build the template';

    test('the manifest gets the new package, label and version', () {
      final manifest = readZip(template.readAsBytesSync())
          .firstWhere((e) => e.name == 'AndroidManifest.xml')
          .content();
      final patched = BinaryXml.parse(patchManifest(manifest, _spec(const {})));
      expect(
        patched.attribute('manifest', 'package')!.stringValue,
        'com.example.todo',
      );
      expect(
        patched.attribute('manifest', 'versionName')!.stringValue,
        '2.1.0',
      );
      expect(patched.attribute('manifest', 'versionCode')!.data, 7);
      expect(patched.attribute('application', 'label')!.stringValue, '待办');
      final values = [for (final a in patched.attributes) ?a.stringValue];
      expect(values, contains('com.example.todo.androidx-startup'));
      expect(
        values,
        contains('com.example.todo.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'),
      );
      // Classes keep their package.
      expect(values, contains('dev.flutterluabridge.lua_player.MainActivity'));
    }, skip: skip);

    test(
      'the APK verifies with apksigner and carries the bundle',
      () async {
        final app = LuaApp(
          name: '待办',
          modules: {
            'main': 'return App { view = function() return Text { "hi" } end }',
          },
        );
        final apk = buildApk(
          template: template.readAsBytesSync(),
          spec: _spec(app.toBundleFiles()),
          key: key,
          certificate: certificate,
        );
        final entries = readZip(apk);
        expect(
          entries.map((e) => e.name),
          containsAll([
            'assets/flutter_assets/lua_app/main.lua',
            'assets/flutter_assets/lua_app/bundle.json',
            'assets/flutter_assets/lua_app/app.json',
          ]),
        );
        expect(entries.where((e) => e.name.endsWith('.RSA')), isEmpty);
        final read = await LuaApp.load(
          (path) async => entries
              .firstWhere(
                (e) => e.name == 'assets/flutter_assets/lua_app/$path',
              )
              .content(),
        );
        expect(read.modules.keys, ['main']);
        expect(
          utf8.decode(
            entries
                .firstWhere(
                  (e) => e.name == 'assets/flutter_assets/lua_app/app.json',
                )
                .content(),
          ),
          contains('待办'),
        );

        final apksigner = _buildTool('apksigner');
        final aapt2 = _buildTool('aapt2');
        if (apksigner == null || aapt2 == null) {
          markTestSkipped('no Android build-tools');
          return;
        }
        final dir = await Directory.systemTemp.createTemp('lua_apk');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/app.apk')..writeAsBytesSync(apk);
        final verify = await Process.run(apksigner, [
          'verify',
          '--verbose',
          '--min-sdk-version',
          '24',
          file.path,
        ]);
        expect(verify.exitCode, 0, reason: '${verify.stdout}${verify.stderr}');
        expect(
          '${verify.stdout}',
          contains('Verified using v2 scheme (APK Signature Scheme v2): true'),
        );
        final badging = await Process.run(aapt2, [
          'dump',
          'badging',
          file.path,
        ]);
        expect(badging.exitCode, 0, reason: '${badging.stderr}');
        expect(
          '${badging.stdout}',
          contains(
            "package: name='com.example.todo' versionCode='7' versionName='2.1.0'",
          ),
        );
        expect('${badging.stdout}', contains("application-label:'待办'"));
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    // LUA_APK_OUT=/path/app.apk writes the multi-page template as an APK
    // signed with a 2048-bit key, to try on a device.
    final out = Platform.environment['LUA_APK_OUT'];
    test('writes a sample APK to LUA_APK_OUT', () async {
      final template = templates.firstWhere((t) => t.name == '多页面');
      final app = LuaApp(
        name: '多页面示例',
        modules: {
          for (final MapEntry(key: path, value: source)
              in template.files.entries)
            path.substring(0, path.length - 4).replaceAll('/', '.'): source,
        },
      );
      final key = RsaKey.generate();
      final apk = buildApk(
        template: File('assets/player/lua_player.apk').readAsBytesSync(),
        spec: ApkSpec(
          packageName: 'com.example.pages',
          label: '多页面示例',
          versionName: '1.0.0',
          versionCode: 1,
          bundleFiles: app.toBundleFiles(),
        ),
        key: key,
        certificate: key.selfSignedCertificate('Lua Studio'),
      );
      File(out!).writeAsBytesSync(apk);
    }, skip: skip ?? (out == null ? 'set LUA_APK_OUT' : null));
  });
}

ApkSpec _spec(Map<String, List<int>> files) => ApkSpec(
  packageName: 'com.example.todo',
  label: '待办',
  versionName: '2.1.0',
  versionCode: 7,
  bundleFiles: files,
);

int _offsetOf(Uint8List bytes, Uint8List view) =>
    view.offsetInBytes - bytes.offsetInBytes;
