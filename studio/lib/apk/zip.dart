import 'dart:io';
import 'dart:typed_data';

/// One file of a ZIP archive, with its data as stored (compressed when
/// [method] is [ZipEntry.deflated]).
class ZipEntry {
  ZipEntry({
    required this.name,
    required this.method,
    required this.crc32,
    required this.size,
    required this.data,
    this.dosTime = 0,
    this.dosDate = 0x21, // 1980-01-01
  });

  /// A new entry of [content], deflated unless [store].
  factory ZipEntry.file(String name, List<int> content, {bool store = false}) {
    final bytes = Uint8List.fromList(content);
    return ZipEntry(
      name: name,
      method: store ? stored : deflated,
      crc32: crc32Of(bytes),
      size: bytes.length,
      data: store
          ? bytes
          : Uint8List.fromList(ZLibEncoder(raw: true, level: 6).convert(bytes)),
    );
  }

  static const stored = 0;
  static const deflated = 8;

  final String name;
  final int method;
  final int crc32;

  /// The uncompressed size.
  final int size;

  /// The stored bytes.
  final Uint8List data;
  final int dosTime;
  final int dosDate;

  /// The uncompressed content.
  Uint8List content() => method == stored
      ? data
      : Uint8List.fromList(ZLibDecoder(raw: true).convert(data));
}

/// Reads the entries of a ZIP archive (no ZIP64, no encryption).
List<ZipEntry> readZip(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  var eocd = -1;
  for (
    var i = bytes.length - 22;
    i >= 0 && i >= bytes.length - 22 - 0xffff;
    i--
  ) {
    if (view.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('Not a ZIP archive');
  final count = view.getUint16(eocd + 10, Endian.little);
  var offset = view.getUint32(eocd + 16, Endian.little);
  final entries = <ZipEntry>[];
  for (var i = 0; i < count; i++) {
    if (view.getUint32(offset, Endian.little) != 0x02014b50) {
      throw const FormatException('Damaged ZIP central directory');
    }
    final flags = view.getUint16(offset + 8, Endian.little);
    if (flags & 1 != 0) throw const FormatException('Encrypted ZIP entry');
    final method = view.getUint16(offset + 10, Endian.little);
    final time = view.getUint16(offset + 12, Endian.little);
    final date = view.getUint16(offset + 14, Endian.little);
    final crc = view.getUint32(offset + 16, Endian.little);
    final compressed = view.getUint32(offset + 20, Endian.little);
    final size = view.getUint32(offset + 24, Endian.little);
    final nameLength = view.getUint16(offset + 28, Endian.little);
    final extraLength = view.getUint16(offset + 30, Endian.little);
    final commentLength = view.getUint16(offset + 32, Endian.little);
    final local = view.getUint32(offset + 42, Endian.little);
    final name = String.fromCharCodes(
      bytes.sublist(offset + 46, offset + 46 + nameLength),
    );
    final start =
        local +
        30 +
        view.getUint16(local + 26, Endian.little) +
        view.getUint16(local + 28, Endian.little);
    entries.add(
      ZipEntry(
        name: name,
        method: method,
        crc32: crc,
        size: size,
        data: Uint8List.sublistView(bytes, start, start + compressed),
        dosTime: time,
        dosDate: date,
      ),
    );
    offset += 46 + nameLength + extraLength + commentLength;
  }
  return entries;
}

/// A written ZIP archive in its three parts, as APK signing needs them.
class ZipParts {
  ZipParts(this.entries, this.centralDirectory, this.endOfCentralDirectory);

  /// The local headers and data.
  final Uint8List entries;
  final Uint8List centralDirectory;

  /// The end of central directory record; its CD offset is
  /// `entries.length`.
  final Uint8List endOfCentralDirectory;

  Uint8List toBytes() =>
      (BytesBuilder(copy: false)
            ..add(entries)
            ..add(centralDirectory)
            ..add(endOfCentralDirectory))
          .takeBytes();
}

/// Writes [entries]. The data of a stored entry starts at a multiple of
/// [alignment] for it (4 by default, 16 KiB for `.so` files, as Android
/// maps them directly), padded with an alignment extra field as
/// `apksigner` writes it.
ZipParts writeZip(List<ZipEntry> entries, {int Function(ZipEntry)? alignment}) {
  alignment ??= defaultAlignment;
  final body = BytesBuilder(copy: false);
  final directory = BytesBuilder(copy: false);
  for (final entry in entries) {
    final name = Uint8List.fromList(entry.name.codeUnits);
    if (entry.name.codeUnits.any((c) => c > 0x7f)) {
      throw FormatException('Non-ASCII ZIP entry name ${entry.name}');
    }
    final offset = body.length;
    var extra = Uint8List(0);
    if (entry.method == ZipEntry.stored) {
      final align = alignment(entry);
      final dataStart = offset + 30 + name.length + 6;
      final padding = (align - dataStart % align) % align;
      extra = Uint8List(6 + padding);
      ByteData.sublistView(extra)
        ..setUint16(0, 0xd935, Endian.little)
        ..setUint16(2, 2 + padding, Endian.little)
        ..setUint16(4, align, Endian.little);
    }
    final local = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 0x0800, Endian.little) // UTF-8 names
      ..setUint16(8, entry.method, Endian.little)
      ..setUint16(10, entry.dosTime, Endian.little)
      ..setUint16(12, entry.dosDate, Endian.little)
      ..setUint32(14, entry.crc32, Endian.little)
      ..setUint32(18, entry.data.length, Endian.little)
      ..setUint32(22, entry.size, Endian.little)
      ..setUint16(26, name.length, Endian.little)
      ..setUint16(28, extra.length, Endian.little);
    body
      ..add(local.buffer.asUint8List())
      ..add(name)
      ..add(extra)
      ..add(entry.data);
    final central = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 20, Endian.little)
      ..setUint16(8, 0x0800, Endian.little)
      ..setUint16(10, entry.method, Endian.little)
      ..setUint16(12, entry.dosTime, Endian.little)
      ..setUint16(14, entry.dosDate, Endian.little)
      ..setUint32(16, entry.crc32, Endian.little)
      ..setUint32(20, entry.data.length, Endian.little)
      ..setUint32(24, entry.size, Endian.little)
      ..setUint16(28, name.length, Endian.little)
      ..setUint32(42, offset, Endian.little);
    directory
      ..add(central.buffer.asUint8List())
      ..add(name);
  }
  final entriesBytes = body.takeBytes();
  final cd = directory.takeBytes();
  final eocd = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, entries.length, Endian.little)
    ..setUint16(10, entries.length, Endian.little)
    ..setUint32(12, cd.length, Endian.little)
    ..setUint32(16, entriesBytes.length, Endian.little);
  return ZipParts(entriesBytes, cd, eocd.buffer.asUint8List());
}

/// 16 KiB for native libraries, which Android maps from the APK, 4 bytes
/// for other stored files such as `resources.arsc`.
int defaultAlignment(ZipEntry entry) => entry.name.endsWith('.so') ? 16384 : 4;

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

/// The CRC-32 of [bytes], as ZIP stores it.
int crc32Of(List<int> bytes) {
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc = _crcTable[(crc ^ b) & 0xff] ^ (crc >>> 8);
  }
  return crc ^ 0xffffffff;
}
