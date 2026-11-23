import 'dart:convert';
import 'dart:typed_data';

/// A compiled (binary) Android XML file such as the `AndroidManifest.xml`
/// of an APK, with just enough support to change attribute values.
///
/// The file is a header, a string pool, a resource map and a flat list of
/// element chunks. Attributes are fixed-size records pointing into the
/// string pool, so a value is changed by appending a string to the pool
/// and pointing the attribute at it; only the pool is written again.
class BinaryXml {
  BinaryXml.parse(Uint8List bytes) : _bytes = Uint8List.fromList(bytes) {
    final view = ByteData.sublistView(_bytes);
    if (view.getUint16(0, Endian.little) != _xmlType) {
      throw const FormatException('Not a binary XML file');
    }
    var offset = view.getUint16(2, Endian.little);
    while (offset < _bytes.length) {
      final type = view.getUint16(offset, Endian.little);
      final size = view.getUint32(offset + 4, Endian.little);
      if (type == _stringPoolType && _poolOffset == null) {
        _poolOffset = offset;
        _poolSize = size;
        _readPool(view, offset);
      } else if (type == _startElementType) {
        _elements.add(offset);
      }
      offset += size;
    }
    if (_poolOffset == null) throw const FormatException('No string pool');
  }

  static const _xmlType = 0x0003;
  static const _stringPoolType = 0x0001;
  static const _startElementType = 0x0102;
  static const _utf8Flag = 0x100;

  static const typeReference = 0x01;
  static const typeString = 0x03;
  static const typeIntDec = 0x10;

  final Uint8List _bytes;
  int? _poolOffset;
  int _poolSize = 0;
  int _poolFlags = 0;
  final List<String> strings = [];
  final List<int> _elements = [];

  void _readPool(ByteData view, int offset) {
    final count = view.getUint32(offset + 8, Endian.little);
    final styles = view.getUint32(offset + 12, Endian.little);
    if (styles != 0) throw const FormatException('Styled strings unsupported');
    _poolFlags = view.getUint32(offset + 16, Endian.little);
    final stringsStart = offset + view.getUint32(offset + 20, Endian.little);
    final headerSize = view.getUint16(offset + 2, Endian.little);
    final utf8Pool = _poolFlags & _utf8Flag != 0;
    for (var i = 0; i < count; i++) {
      var p =
          stringsStart +
          view.getUint32(offset + headerSize + 4 * i, Endian.little);
      if (utf8Pool) {
        p += _bytes[p] & 0x80 != 0 ? 2 : 1; // length in characters
        var length = _bytes[p];
        if (length & 0x80 != 0) {
          length = ((length & 0x7f) << 8) | _bytes[p + 1];
          p += 2;
        } else {
          p += 1;
        }
        strings.add(utf8.decode(_bytes.sublist(p, p + length)));
      } else {
        var length = view.getUint16(p, Endian.little);
        if (length & 0x8000 != 0) {
          length =
              ((length & 0x7fff) << 16) | view.getUint16(p + 2, Endian.little);
          p += 4;
        } else {
          p += 2;
        }
        strings.add(
          String.fromCharCodes(
            Uint16List.fromList([
              for (var j = 0; j < length; j++)
                view.getUint16(p + 2 * j, Endian.little),
            ]),
          ),
        );
      }
    }
  }

  /// The attributes of every element, in document order.
  Iterable<XmlAttribute> get attributes sync* {
    final view = ByteData.sublistView(_bytes);
    for (final element in _elements) {
      final name = strings[view.getUint32(element + 20, Endian.little)];
      final start = view.getUint16(element + 24, Endian.little);
      final size = view.getUint16(element + 26, Endian.little);
      final count = view.getUint16(element + 28, Endian.little);
      for (var i = 0; i < count; i++) {
        yield XmlAttribute._(this, name, element + 16 + start + i * size);
      }
    }
  }

  /// The attribute [name] of the first element named [element].
  XmlAttribute? attribute(String element, String name) {
    for (final attribute in attributes) {
      if (attribute.element == element && attribute.name == name) {
        return attribute;
      }
    }
    return null;
  }

  int _addString(String value) {
    final index = strings.indexOf(value);
    if (index >= 0) return index;
    strings.add(value);
    return strings.length - 1;
  }

  /// The file with the changed attributes.
  Uint8List toBytes() {
    final pool = _encodePool();
    final out = BytesBuilder(copy: false)
      ..add(_bytes.sublist(0, _poolOffset))
      ..add(pool)
      ..add(_bytes.sublist(_poolOffset! + _poolSize));
    final bytes = out.takeBytes();
    ByteData.sublistView(bytes).setUint32(4, bytes.length, Endian.little);
    return bytes;
  }

  Uint8List _encodePool() {
    final utf8Pool = _poolFlags & _utf8Flag != 0;
    final data = BytesBuilder();
    final offsets = <int>[];
    for (final value in strings) {
      offsets.add(data.length);
      if (utf8Pool) {
        final encoded = utf8.encode(value);
        data
          ..add(_utf8Length(value.length))
          ..add(_utf8Length(encoded.length))
          ..add(encoded)
          ..addByte(0);
      } else {
        final units = value.codeUnits;
        final header = ByteData(units.length > 0x7fff ? 4 : 2);
        if (units.length > 0x7fff) {
          header
            ..setUint16(0, 0x8000 | (units.length >> 16), Endian.little)
            ..setUint16(2, units.length & 0xffff, Endian.little);
        } else {
          header.setUint16(0, units.length, Endian.little);
        }
        final body = ByteData(units.length * 2 + 2);
        for (var i = 0; i < units.length; i++) {
          body.setUint16(i * 2, units[i], Endian.little);
        }
        data
          ..add(header.buffer.asUint8List())
          ..add(body.buffer.asUint8List());
      }
    }
    while (data.length % 4 != 0) {
      data.addByte(0);
    }
    const headerSize = 28;
    final stringsStart = headerSize + 4 * strings.length;
    final total = stringsStart + data.length;
    final header = ByteData(stringsStart)
      ..setUint16(0, _stringPoolType, Endian.little)
      ..setUint16(2, headerSize, Endian.little)
      ..setUint32(4, total, Endian.little)
      ..setUint32(8, strings.length, Endian.little)
      ..setUint32(12, 0, Endian.little)
      ..setUint32(16, _poolFlags & ~1, Endian.little) // no longer sorted
      ..setUint32(20, stringsStart, Endian.little)
      ..setUint32(24, 0, Endian.little);
    for (var i = 0; i < offsets.length; i++) {
      header.setUint32(headerSize + 4 * i, offsets[i], Endian.little);
    }
    return (BytesBuilder(copy: false)
          ..add(header.buffer.asUint8List())
          ..add(data.takeBytes()))
        .takeBytes();
  }

  static List<int> _utf8Length(int length) =>
      length > 0x7f ? [0x80 | (length >> 8), length & 0xff] : [length];
}

/// One attribute record of a [BinaryXml] element.
class XmlAttribute {
  XmlAttribute._(this._xml, this.element, this._offset);

  final BinaryXml _xml;

  /// The name of the element the attribute belongs to.
  final String element;
  final int _offset;

  ByteData get _view => ByteData.sublistView(_xml._bytes);

  String get name => _xml.strings[_view.getUint32(_offset + 4, Endian.little)];

  int get type => _xml._bytes[_offset + 15];
  int get data => _view.getUint32(_offset + 16, Endian.little);

  /// The value when it is a string.
  String? get stringValue =>
      type == BinaryXml.typeString ? _xml.strings[data] : null;

  set stringValue(String? value) {
    final index = _xml._addString(value!);
    _view
      ..setUint32(_offset + 8, index, Endian.little) // raw value
      ..setUint16(_offset + 12, 8, Endian.little)
      ..setUint32(_offset + 16, index, Endian.little);
    _xml._bytes[_offset + 14] = 0;
    _xml._bytes[_offset + 15] = BinaryXml.typeString;
  }

  set intValue(int value) {
    _view
      ..setUint32(_offset + 8, 0xffffffff, Endian.little)
      ..setUint32(_offset + 16, value, Endian.little);
    _xml._bytes[_offset + 15] = BinaryXml.typeIntDec;
  }

  @override
  String toString() =>
      '<$element $name=${stringValue ?? '0x${data.toRadixString(16)}'}>';
}
