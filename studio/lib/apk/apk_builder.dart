import 'dart:typed_data';

import 'axml.dart';
import 'signer.dart';
import 'zip.dart';

/// What to put into a packaged app.
class ApkSpec {
  ApkSpec({
    required this.packageName,
    required this.label,
    required this.versionName,
    required this.versionCode,
    required this.bundleFiles,
  }) {
    if (!isValidPackageName(packageName)) {
      throw FormatException('"$packageName" is not a valid package name');
    }
  }

  /// The application id, such as `com.example.todo`.
  final String packageName;

  /// The name under the launcher icon.
  final String label;
  final String versionName;
  final int versionCode;

  /// The Lua bundle (`bundle.json`, modules, `app.json`) by path.
  final Map<String, List<int>> bundleFiles;

  static bool isValidPackageName(String name) =>
      RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$')
          .hasMatch(name);
}

/// Where the player reads its Lua bundle inside the APK.
const bundleDirectory = 'assets/flutter_assets/lua_app/';

/// Builds an APK from [template], the release APK of `lua_player`, the way
/// AndroLua does on the device:
///
/// 1. drops the old signature files and the template's Lua bundle;
/// 2. adds the bundle of [spec] under [bundleDirectory];
/// 3. changes the package name, label and version in the binary
///    `AndroidManifest.xml` (relative component class names are made
///    absolute, so the template's classes are still found);
/// 4. writes the archive with aligned stored entries and signs it with APK
///    Signature Scheme v2 using [key] and [certificate].
Uint8List buildApk({
  required Uint8List template,
  required ApkSpec spec,
  required RsaKey key,
  required Uint8List certificate,
}) {
  final entries = <ZipEntry>[];
  for (final entry in readZip(template)) {
    final name = entry.name;
    if (name.startsWith(bundleDirectory) || _isSignatureFile(name)) continue;
    if (name == 'AndroidManifest.xml') {
      entries.add(ZipEntry.file(name, patchManifest(entry.content(), spec)));
    } else {
      entries.add(entry);
    }
  }
  for (final MapEntry(key: path, value: bytes) in spec.bundleFiles.entries) {
    entries.add(ZipEntry.file('$bundleDirectory$path', bytes));
  }
  return signApkV2(writeZip(entries), key, certificate);
}

bool _isSignatureFile(String name) =>
    name.startsWith('META-INF/') &&
    (name == 'META-INF/MANIFEST.MF' ||
        RegExp(r'\.(SF|RSA|DSA|EC)$').hasMatch(name));

/// Elements whose `android:name` is a class.
const _components = {
  'application',
  'activity',
  'activity-alias',
  'service',
  'receiver',
  'provider',
};

/// Changes package name, label and version of a binary manifest.
Uint8List patchManifest(Uint8List manifest, ApkSpec spec) {
  final xml = BinaryXml.parse(manifest);
  final package = xml.attribute('manifest', 'package');
  final old = package?.stringValue;
  if (package == null || old == null) {
    throw const FormatException('The manifest has no package');
  }
  for (final attribute in xml.attributes.toList()) {
    final value = attribute.stringValue;
    if (value == null) continue;
    if (attribute.name == 'name' &&
        _components.contains(attribute.element) &&
        value.startsWith('.')) {
      attribute.stringValue = '$old$value';
    } else if ((attribute.name == 'authorities' ||
            (attribute.name == 'name' &&
                (attribute.element == 'permission' ||
                    attribute.element == 'uses-permission'))) &&
        value.startsWith('$old.')) {
      attribute.stringValue = spec.packageName + value.substring(old.length);
    } else if (attribute.name == 'taskAffinity' && value == old) {
      attribute.stringValue = spec.packageName;
    }
  }
  package.stringValue = spec.packageName;
  xml.attribute('manifest', 'versionName')?.stringValue = spec.versionName;
  xml.attribute('manifest', 'versionCode')?.intValue = spec.versionCode;
  final label = xml.attribute('application', 'label');
  if (label != null) label.stringValue = spec.label;
  for (final attribute in xml.attributes.toList()) {
    if (attribute.element == 'activity' && attribute.name == 'label') {
      attribute.stringValue = spec.label;
    }
  }
  return xml.toBytes();
}
