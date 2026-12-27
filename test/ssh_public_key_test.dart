import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/ssh_key_generator.dart';
import 'package:pullread/src/git/ssh_public_key.dart';

void main() {
  test('extracts the public key line from a generated private key', () async {
    final pair = await generateSshEd25519Key(comment: 'device key');
    final extracted = extractSshPublicKeyFromPrivateKey(pair.privateKey);
    expect(extracted, isNotNull);
    expect(extracted, startsWith('ssh-ed25519 '));
    expect(pair.publicKey, startsWith('$extracted device key'));
    expect(extracted, extractSshPublicKeyFromPrivateKey(pair.privateKey));
  });

  test('rejects malformed and non-OpenSSH keys', () async {
    expect(extractSshPublicKeyFromPrivateKey(''), isNull);
    expect(
      extractSshPublicKeyFromPrivateKey(
        '-----BEGIN OPENSSH PRIVATE KEY-----\nnot base64!\n'
        '-----END OPENSSH PRIVATE KEY-----\n',
      ),
      isNull,
    );
    expect(
      extractSshPublicKeyFromPrivateKey(
        '-----BEGIN RSA PRIVATE KEY-----\nAAAA\n'
        '-----END RSA PRIVATE KEY-----\n',
      ),
      isNull,
    );
    final pair = await generateSshEd25519Key();
    expect(extractSshPublicKeyFromPrivateKey(pair.publicKey), isNull);
    final lines = pair.privateKey.trim().split('\n');
    expect(
      extractSshPublicKeyFromPrivateKey(
        '${lines.sublist(0, lines.length - 2).join('\n')}\n'
        '${lines.last}',
      ),
      isNotNull,
    );
  });
}
