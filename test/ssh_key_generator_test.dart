import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/ssh_key_generator.dart';

void main() {
  test('generates a valid OpenSSH ed25519 key pair', () async {
    final pair = await generateSshEd25519Key(comment: '  pullread   test  ');
    expect(isLikelySshPrivateKey(pair.privateKey), isTrue);
    expect(
      pair.privateKey,
      startsWith('-----BEGIN OPENSSH PRIVATE KEY-----\n'),
    );
    expect(pair.privateKey, endsWith('-----END OPENSSH PRIVATE KEY-----\n'));
    expect(pair.comment, 'pullread test');

    final publicParts = pair.publicKey.split(' ');
    expect(publicParts.length, greaterThanOrEqualTo(3));
    expect(publicParts[0], 'ssh-ed25519');
    expect(publicParts.sublist(2).join(' '), 'pullread test');
    final publicBlobB64 = publicParts[1];

    final lines = pair.privateKey
        .split('\n')
        .where((line) => line.isNotEmpty)
        .toList();
    final der = base64.decode(lines.sublist(1, lines.length - 1).join());
    final magic = utf8.encode('openssh-key-v1\x00');
    expect(der.sublist(0, magic.length), magic);

    var offset = magic.length;
    List<int> readStringBytes() {
      final length =
          (der[offset] << 24) |
          (der[offset + 1] << 16) |
          (der[offset + 2] << 8) |
          der[offset + 3];
      offset += 4;
      final value = der.sublist(offset, offset + length);
      offset += length;
      return value;
    }

    expect(utf8.decode(readStringBytes()), 'none');
    expect(utf8.decode(readStringBytes()), 'none');
    expect(readStringBytes(), isEmpty);
    expect(der.sublist(offset, offset + 4), [0, 0, 0, 1]);
    offset += 4;
    final publicBlob = readStringBytes();
    expect(base64.encode(publicBlob), publicBlobB64);
    final privateSection = readStringBytes();
    expect(privateSection.sublist(0, 4), privateSection.sublist(4, 8));
    expect(offset, der.length);

    var p = 8;
    int readPrivateLen() {
      final length =
          (privateSection[p] << 24) |
          (privateSection[p + 1] << 16) |
          (privateSection[p + 2] << 8) |
          privateSection[p + 3];
      p += 4;
      return length;
    }

    final keyTypeLen = readPrivateLen();
    expect(
      utf8.decode(privateSection.sublist(p, p + keyTypeLen)),
      'ssh-ed25519',
    );
    p += keyTypeLen;
    final pubLen = readPrivateLen();
    final publicKeyBytes = privateSection.sublist(p, p + pubLen);
    p += pubLen;
    expect(publicKeyBytes, publicBlob.sublist(publicBlob.length - 32));
    final privLen = readPrivateLen();
    final privateKeyBytes = privateSection.sublist(p, p + privLen);
    p += privLen;
    expect(privLen, 64);
    expect(privateKeyBytes.sublist(32), publicKeyBytes);
    final commentLen = readPrivateLen();
    expect(
      utf8.decode(privateSection.sublist(p, p + commentLen)),
      'pullread test',
    );
    p += commentLen;
    final padding = privateSection.sublist(p);
    for (var i = 0; i < padding.length; i++) {
      expect(padding[i], i + 1);
    }
    expect(privateSection.length % 8, 0);
  });

  test(
    'two generated keys are different and default comment is used',
    () async {
      final first = await generateSshEd25519Key();
      final second = await generateSshEd25519Key();
      expect(first.privateKey, isNot(second.privateKey));
      expect(first.publicKey, isNot(second.publicKey));
      expect(first.publicKey, startsWith('ssh-ed25519 '));
      expect(first.publicKey, endsWith(' pullread'));
    },
  );
}
