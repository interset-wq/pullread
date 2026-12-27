import 'dart:convert';

const _openSshMagic = 'openssh-key-v1\x00';
const _maxOpenSshKeyLength = 200 * 1024;

/// Extracts the `ssh-ed25519 AAAA…` / `ecdsa-sha2-… AAAA…` public key line from
/// an OpenSSH (`openssh-key-v1`) private key, including passphrase-encrypted
/// keys (the public blob is stored unencrypted by the format).
///
/// Returns null for other private-key formats or malformed input.
String? extractSshPublicKeyFromPrivateKey(String privateKey) {
  if (privateKey.length > _maxOpenSshKeyLength) return null;
  final lines = privateKey.replaceAll('\r\n', '\n').split('\n');
  var begin = -1;
  var end = -1;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line == '-----BEGIN OPENSSH PRIVATE KEY-----' && begin < 0) {
      begin = i;
    } else if (line == '-----END OPENSSH PRIVATE KEY-----' && begin >= 0) {
      end = i;
      break;
    }
  }
  if (begin < 0 || end <= begin) return null;

  final body = [
    for (final line in lines.sublist(begin + 1, end))
      if (line.trim().isNotEmpty) line.trim(),
  ].join();
  if (body.isEmpty || body.length > _maxOpenSshKeyLength) return null;

  late final List<int> data;
  try {
    data = base64.decode(body);
  } on FormatException {
    return null;
  }
  if (data.length < _openSshMagic.length + 4) return null;
  final magic = String.fromCharCodes(data.sublist(0, _openSshMagic.length));
  if (magic != _openSshMagic) return null;

  var cursor = _openSshMagic.length;

  int readUint32() {
    if (cursor + 4 > data.length) throw const FormatException('truncated');
    final value =
        (data[cursor] << 24) |
        (data[cursor + 1] << 16) |
        (data[cursor + 2] << 8) |
        data[cursor + 3];
    cursor += 4;
    return value;
  }

  List<int> readString() {
    final length = readUint32();
    if (length < 0 || cursor + length > data.length) {
      throw const FormatException('truncated');
    }
    final value = data.sublist(cursor, cursor + length);
    cursor += length;
    return value;
  }

  try {
    readString(); // cipher name
    readString(); // kdf name
    readString(); // kdf options
    final keyCount = readUint32();
    if (keyCount != 1) return null;
    final publicBlob = readString();
    if (publicBlob.length < 4) return null;
    final typeLength =
        (publicBlob[0] << 24) |
        (publicBlob[1] << 16) |
        (publicBlob[2] << 8) |
        publicBlob[3];
    // The blob must contain one key-type string plus key material.
    if (typeLength <= 0 ||
        typeLength > 128 ||
        4 + typeLength >= publicBlob.length) {
      return null;
    }
    final keyType = ascii.decode(
      publicBlob.sublist(4, 4 + typeLength),
      allowInvalid: true,
    );
    if (!RegExp(r'^[A-Za-z0-9@._+-]+$').hasMatch(keyType)) return null;
    return '$keyType ${base64.encode(publicBlob)}';
  } on FormatException {
    return null;
  }
}
