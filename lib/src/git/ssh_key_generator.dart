import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// A freshly generated Ed25519 key pair in OpenSSH formats.
class GeneratedSshKey {
  const GeneratedSshKey({
    required this.privateKey,
    required this.publicKey,
    required this.comment,
  });

  /// `-----BEGIN OPENSSH PRIVATE KEY-----` text accepted by PullRead/libssh2.
  final String privateKey;

  /// One-line `ssh-ed25519 AAAA… comment` public key for the Git host.
  final String publicKey;

  final String comment;
}

/// Generates an unencrypted OpenSSH ed25519 key pair in pure Dart.
///
/// The private key uses the `openssh-key-v1` format with cipher/kdf `none`
/// (no passphrase); PullRead stores it in the platform secure storage when the
/// user saves it. The public key line is ready to paste into GitHub, GitLab,
/// Gitee, GitCode, AtomGit or a self-hosted Git server.
Future<GeneratedSshKey> generateSshEd25519Key({
  String comment = 'pullread',
  Random? random,
}) async {
  final safeComment = comment
      .replaceAll(RegExp(r'[\r\n]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  final effectiveComment = safeComment.isEmpty ? 'pullread' : safeComment;

  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPair();
  final seed = await keyPair.extractPrivateKeyBytes();
  final publicKey = await keyPair.extractPublicKey();
  final publicBytes = publicKey.bytes;
  if (seed.length != 32 || publicBytes.length != 32) {
    throw StateError('Unexpected Ed25519 key length');
  }

  final publicBlob =
      _sshString(utf8.encode('ssh-ed25519')) + _sshString(publicBytes);
  final publicLine =
      'ssh-ed25519 ${base64.encode(publicBlob)} $effectiveComment';

  final checkBytes = _randomBytes(4, random ?? Random.secure());
  final privateSection = BytesBuilder(copy: false)
    ..add(checkBytes)
    ..add(checkBytes)
    ..add(_sshString(utf8.encode('ssh-ed25519')))
    ..add(_sshString(publicBytes))
    ..add(_sshString(<int>[...seed, ...publicBytes]))
    ..add(_sshString(utf8.encode(effectiveComment)));
  final privateBytes = privateSection.toBytes();
  final paddingLength = (8 - privateBytes.length % 8) % 8;
  final paddedPrivate = <int>[
    ...privateBytes,
    for (var i = 1; i <= paddingLength; i++) i,
  ];

  final outer = BytesBuilder(copy: false)
    ..add(ascii.encode('openssh-key-v1\x00'))
    ..add(_sshString(utf8.encode('none')))
    ..add(_sshString(utf8.encode('none')))
    ..add(_sshString(const <int>[]))
    ..add(_uint32(1))
    ..add(_sshString(publicBlob))
    ..add(_sshString(paddedPrivate));
  final encoded = base64.encode(outer.toBytes());
  final wrapped = <String>[];
  for (var i = 0; i < encoded.length; i += 70) {
    final end = i + 70 < encoded.length ? i + 70 : encoded.length;
    wrapped.add(encoded.substring(i, end));
  }
  final privatePem =
      '-----BEGIN OPENSSH PRIVATE KEY-----\n'
      '${wrapped.join('\n')}\n'
      '-----END OPENSSH PRIVATE KEY-----\n';

  return GeneratedSshKey(
    privateKey: privatePem,
    publicKey: publicLine,
    comment: effectiveComment,
  );
}

Uint8List _randomBytes(int length, Random random) =>
    Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

List<int> _uint32(int value) => <int>[
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

List<int> _sshString(List<int> bytes) => <int>[
  ..._uint32(bytes.length),
  ...bytes,
];
