import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'apk/apk_builder.dart';
import 'apk/signer.dart';
import 'projects.dart';

/// The `lua_player` release APK every app is built from. It is not in the
/// repository: `tool/build_player.sh` builds it into this asset.
const templateAsset = 'assets/player/lua_player.apk';

/// Packages projects as APKs, signed with a key kept in [keyDirectory].
class Packager {
  Packager({required this.keyDirectory, required this.outputDirectory});

  final Directory keyDirectory;
  final Directory outputDirectory;

  File get _keyFile => File('${keyDirectory.path}/signing_key.json');
  File get _certificateFile => File('${keyDirectory.path}/signing_cert.der');

  /// Whether the signing key exists (generating it takes a few seconds).
  bool get hasKey => _keyFile.existsSync() && _certificateFile.existsSync();

  /// The signing key and certificate, generated once.
  Future<(RsaKey, Uint8List)> signingKey() async {
    if (hasKey) {
      return (
        RsaKey.fromJson(
          jsonDecode(await _keyFile.readAsString()) as Map<String, Object?>,
        ),
        await _certificateFile.readAsBytes(),
      );
    }
    final (keyJson, certificate) = await Isolate.run(() {
      final key = RsaKey.generate();
      return (key.toJson(), key.selfSignedCertificate('Lua Studio'));
    });
    await keyDirectory.create(recursive: true);
    await _keyFile.writeAsString(jsonEncode(keyJson));
    await _certificateFile.writeAsBytes(certificate);
    return (RsaKey.fromJson(keyJson), certificate);
  }

  /// Loads the template APK, or explains how to build it.
  static Future<Uint8List> loadTemplate(AssetBundle bundle) async {
    try {
      final data = await bundle.load(templateAsset);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {
      throw StateError(
        '这个 Lua Studio 没有内置打包模板。在仓库里运行 '
        'studio/tool/build_player.sh 后重新构建 Lua Studio。',
      );
    }
  }

  /// Builds [project] and writes `<label>-<version>.apk` to
  /// [outputDirectory]. [progress] receives each step.
  Future<File> package(
    Project project,
    Uint8List template, {
    void Function(String step)? progress,
  }) async {
    progress?.call(hasKey ? '读取签名密钥' : '第一次打包：生成签名密钥（RSA 2048）');
    final (key, certificate) = await signingKey();
    progress?.call('打包 Lua 代码');
    final settings = project.settings;
    final spec = ApkSpec(
      packageName: settings.packageName,
      label: settings.label,
      versionName: settings.versionName,
      versionCode: settings.versionCode,
      bundleFiles: project.toApp().toBundleFiles(),
    );
    progress?.call('写入 APK、修改清单、签名');
    final keyJson = key.toJson();
    final apk = await Isolate.run(
      () => buildApk(
        template: template,
        spec: spec,
        key: RsaKey.fromJson(keyJson),
        certificate: certificate,
      ),
    );
    await outputDirectory.create(recursive: true);
    final name = settings.label.replaceAll(RegExp(r'[^\w一-鿿.-]'), '_');
    final file = File(
      '${outputDirectory.path}/$name-${settings.versionName}.apk',
    );
    await file.writeAsBytes(apk);
    progress?.call('完成：${(apk.length / 1048576).toStringAsFixed(1)} MB');
    return file;
  }
}

/// Opens the system installer for an APK (Android only).
Future<void> installApk(File apk) =>
    const MethodChannel('lua_studio/apk').invokeMethod('install', apk.path);
