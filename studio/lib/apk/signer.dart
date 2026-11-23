import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'zip.dart';

/// An RSA private key, generated on the device and kept by the studio, so
/// that every version of a packaged app is signed alike and installs over
/// the previous one.
class RsaKey {
  RsaKey({
    required this.n,
    required this.e,
    required this.d,
    required this.p,
    required this.q,
  });

  /// Generates a key of [bits] bits with exponent 65537.
  factory RsaKey.generate({int bits = 2048, Random? random}) {
    random ??= Random.secure();
    final e = BigInt.from(65537);
    while (true) {
      final p = _prime(bits ~/ 2, random);
      final q = _prime(bits - bits ~/ 2, random);
      if (p == q) continue;
      final n = p * q;
      if (n.bitLength != bits) continue;
      final phi = (p - BigInt.one) * (q - BigInt.one);
      if (phi.gcd(e) != BigInt.one) continue;
      return RsaKey(n: n, e: e, d: e.modInverse(phi), p: p, q: q);
    }
  }

  factory RsaKey.fromJson(Map<String, Object?> json) {
    BigInt read(String key) => BigInt.parse(json[key]! as String, radix: 16);
    return RsaKey(
      n: read('n'),
      e: read('e'),
      d: read('d'),
      p: read('p'),
      q: read('q'),
    );
  }

  final BigInt n, e, d, p, q;

  Map<String, String> toJson() => {
    for (final (name, value) in [
      ('n', n),
      ('e', e),
      ('d', d),
      ('p', p),
      ('q', q),
    ])
      name: value.toRadixString(16),
  };

  int get _length => (n.bitLength + 7) ~/ 8;

  /// RSASSA-PKCS1-v1_5 with SHA-256 over [message].
  Uint8List signSha256(List<int> message) {
    final digest = sha256.convert(message).bytes;
    final t = [..._sha256DigestInfo, ...digest];
    final k = _length;
    final em = Uint8List(k)
      ..[1] = 1
      ..fillRange(2, k - t.length - 1, 0xff)
      ..setRange(k - t.length, k, t);
    final m = _toBigInt(em);
    // Chinese remainder theorem: four times faster than m^d mod n.
    final dp = d % (p - BigInt.one);
    final dq = d % (q - BigInt.one);
    final qInverse = q.modInverse(p);
    final m1 = m.modPow(dp, p);
    final m2 = m.modPow(dq, q);
    final h = (qInverse * (m1 - m2)) % p;
    return _toBytes(m2 + h * q, k);
  }

  /// The DER SubjectPublicKeyInfo of the public key.
  Uint8List get subjectPublicKeyInfo => _der(0x30, [
    _algorithm(_rsaEncryption),
    _bitString(_der(0x30, [_integer(n), _integer(e)])),
  ]);

  /// A self-signed X.509 certificate for [commonName], valid until 2051.
  Uint8List selfSignedCertificate(String commonName) {
    final name = _der(0x30, [
      _der(0x31, [
        _der(0x30, [
          _oid('2.5.4.3'),
          _der(0x0c, [utf8.encode(commonName)]),
        ]),
      ]),
    ]);
    final serial = BigInt.parse(
      List.generate(
        16,
        (_) => Random.secure().nextInt(256),
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      radix: 16,
    );
    final tbs = _der(0x30, [
      _der(0xa0, [_integer(BigInt.two)]), // v3
      _integer(serial),
      _algorithm(_sha256WithRsa),
      name,
      _der(0x30, [
        _der(0x17, [ascii.encode('250101000000Z')]),
        _der(0x18, [ascii.encode('20510101000000Z')]),
      ]),
      name,
      subjectPublicKeyInfo,
    ]);
    return _der(0x30, [
      tbs,
      _algorithm(_sha256WithRsa),
      _bitString(signSha256(tbs)),
    ]);
  }
}

/// Signs a ZIP archive written by [writeZip] with APK Signature Scheme v2
/// (RSASSA-PKCS1-v1_5, SHA-256), which Android 7.0 and later verify, and
/// returns the APK.
///
/// The digests cover the entries, the central directory and the end of
/// central directory record (with its CD offset pointing at the signing
/// block), each in chunks of 1 MiB. The signing block goes between the
/// entries and the central directory.
Uint8List signApkV2(ZipParts zip, RsaKey key, Uint8List certificate) {
  final eocdForDigest = Uint8List.fromList(zip.endOfCentralDirectory);
  ByteData.sublistView(eocdForDigest)
      .setUint32(16, zip.entries.length, Endian.little);
  final digest = _chunkedDigest([
    zip.entries,
    zip.centralDirectory,
    eocdForDigest,
  ]);

  final signedData = [
    ..._prefixed(_prefixed([..._u32(_rsaPkcs1Sha256), ..._prefixed(digest)])),
    ..._prefixed(_prefixed(certificate)),
    ..._prefixed(const []), // no additional attributes
  ];
  final signer = [
    ..._prefixed(signedData),
    ..._prefixed(
      _prefixed([
        ..._u32(_rsaPkcs1Sha256),
        ..._prefixed(key.signSha256(signedData)),
      ]),
    ),
    ..._prefixed(key.subjectPublicKeyInfo),
  ];
  final value = _prefixed(_prefixed(signer));

  final pair = [..._u64(4 + value.length), ..._u32(_v2BlockId), ...value];
  final blockSize = pair.length + 8 + 16;
  final block = Uint8List.fromList([
    ..._u64(blockSize),
    ...pair,
    ..._u64(blockSize),
    ...ascii.encode('APK Sig Block 42'),
  ]);

  final eocd = Uint8List.fromList(zip.endOfCentralDirectory);
  ByteData.sublistView(eocd)
      .setUint32(16, zip.entries.length + block.length, Endian.little);
  return (BytesBuilder(copy: false)
        ..add(zip.entries)
        ..add(block)
        ..add(zip.centralDirectory)
        ..add(eocd))
      .takeBytes();
}

const _v2BlockId = 0x7109871a;
const _rsaPkcs1Sha256 = 0x0103;

Uint8List _chunkedDigest(List<Uint8List> sections) {
  const chunk = 1 << 20;
  final digests = <int>[];
  var count = 0;
  for (final section in sections) {
    for (var start = 0; start < section.length; start += chunk) {
      final end = min(start + chunk, section.length);
      final sink = AccumulatorSink<Digest>();
      sha256.startChunkedConversion(sink)
        ..add([0xa5, ..._u32(end - start)])
        ..add(Uint8List.sublistView(section, start, end))
        ..close();
      digests.addAll(sink.events.single.bytes);
      count++;
    }
  }
  return Uint8List.fromList(
    sha256.convert([0x5a, ..._u32(count), ...digests]).bytes,
  );
}

/// Collects the digest of a chunked conversion.
class AccumulatorSink<T> implements Sink<T> {
  final List<T> events = [];

  @override
  void add(T event) => events.add(event);

  @override
  void close() {}
}

List<int> _u32(int value) =>
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List();

List<int> _u64(int value) =>
    (ByteData(8)..setUint64(0, value, Endian.little)).buffer.asUint8List();

List<int> _prefixed(List<int> bytes) => [..._u32(bytes.length), ...bytes];

// ---- Primes ----------------------------------------------------------------

final _smallPrimes = () {
  final sieve = List.filled(2000, true);
  final primes = <int>[];
  for (var i = 2; i < sieve.length; i++) {
    if (!sieve[i]) continue;
    primes.add(i);
    for (var j = i * i; j < sieve.length; j += i) {
      sieve[j] = false;
    }
  }
  return primes;
}();

BigInt _randomBits(int bits, Random random) {
  final bytes = Uint8List((bits + 7) ~/ 8);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = random.nextInt(256);
  }
  var value = _toBigInt(bytes);
  value = value.toUnsigned(bits);
  // The top two bits set, so the product has the full length; odd.
  return value | (BigInt.from(3) << (bits - 2)) | BigInt.one;
}

BigInt _prime(int bits, Random random) {
  while (true) {
    final candidate = _randomBits(bits, random);
    if (_smallPrimes.any((p) => candidate % BigInt.from(p) == BigInt.zero)) {
      continue;
    }
    if (_millerRabin(candidate, 40, random)) return candidate;
  }
}

bool _millerRabin(BigInt n, int rounds, Random random) {
  final nMinusOne = n - BigInt.one;
  var d = nMinusOne;
  var r = 0;
  while (d.isEven) {
    d >>= 1;
    r++;
  }
  for (var i = 0; i < rounds; i++) {
    final a =
        _randomBits(n.bitLength - 1, random) % (n - BigInt.from(3)) +
        BigInt.two;
    var x = a.modPow(d, n);
    if (x == BigInt.one || x == nMinusOne) continue;
    var composite = true;
    for (var j = 1; j < r; j++) {
      x = x.modPow(BigInt.two, n);
      if (x == nMinusOne) {
        composite = false;
        break;
      }
    }
    if (composite) return false;
  }
  return true;
}

// ---- DER -------------------------------------------------------------------

const _rsaEncryption = '1.2.840.113549.1.1.1';
const _sha256WithRsa = '1.2.840.113549.1.1.11';
const _sha256DigestInfo = [
  0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, //
  0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20,
];

Uint8List _der(int tag, List<List<int>> parts) {
  final content = [for (final part in parts) ...part];
  final length = content.length;
  final List<int> encodedLength;
  if (length < 0x80) {
    encodedLength = [length];
  } else {
    final bytes = <int>[];
    for (var l = length; l > 0; l >>= 8) {
      bytes.insert(0, l & 0xff);
    }
    encodedLength = [0x80 | bytes.length, ...bytes];
  }
  return Uint8List.fromList([tag, ...encodedLength, ...content]);
}

Uint8List _integer(BigInt value) {
  var bytes = _toBytes(value, (value.bitLength + 7) ~/ 8);
  if (bytes.isEmpty || bytes.first & 0x80 != 0) {
    bytes = Uint8List.fromList([0, ...bytes]);
  }
  return _der(0x02, [bytes]);
}

Uint8List _bitString(List<int> bytes) => _der(0x03, [
  [0],
  bytes,
]);

Uint8List _oid(String dotted) {
  final parts = dotted.split('.').map(int.parse).toList();
  final bytes = <int>[parts[0] * 40 + parts[1]];
  for (final part in parts.skip(2)) {
    final chunk = <int>[part & 0x7f];
    for (var v = part >> 7; v > 0; v >>= 7) {
      chunk.insert(0, 0x80 | (v & 0x7f));
    }
    bytes.addAll(chunk);
  }
  return _der(0x06, [bytes]);
}

Uint8List _algorithm(String oid) => _der(0x30, [
  _oid(oid),
  [0x05, 0x00],
]);

BigInt _toBigInt(List<int> bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

Uint8List _toBytes(BigInt value, int length) {
  final bytes = Uint8List(length);
  var v = value;
  for (var i = length - 1; i >= 0; i--) {
    bytes[i] = (v & BigInt.from(0xff)).toInt();
    v >>= 8;
  }
  return bytes;
}
