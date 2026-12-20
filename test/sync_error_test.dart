import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/reader.dart';

void main() {
  group('GitSyncService.friendlyErrorMessage', () {
    test('转换为可行动的中文提示', () {
      expect(
        GitSyncService.friendlyErrorMessage(
          "Exception: reference 'refs/heads/master' not found",
        ),
        contains('仓库是空的'),
      );
      expect(
        GitSyncService.friendlyErrorMessage('No space left on device'),
        contains('存储空间不足'),
      );
      expect(
        GitSyncService.friendlyErrorMessage('unsupported URL protocol'),
        contains('仓库地址格式不受支持'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'authentication required but no callback set',
        ),
        contains('无法访问仓库'),
      );
      expect(
        GitSyncService.friendlyErrorMessage('repository not found'),
        contains('远端仓库不存在或为私有仓库'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'failed to connect: connection reset',
        ),
        contains('网络连接失败'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'could not find repository at path',
        ),
        contains('无法打开本地仓库'),
      );
    });

    test('未知错误保留原文并截断超长内容', () {
      expect(GitSyncService.friendlyErrorMessage('Exception: weird'), 'weird');
      expect(GitSyncService.friendlyErrorMessage('   '), contains('未知错误'));
      final long = GitSyncService.friendlyErrorMessage('x' * 500);
      expect(long.length, lessThanOrEqualTo(301));
      expect(long, endsWith('…'));
    });
  });

  test('本地无效仓库的错误会映射为可读提示', () async {
    final dir = Directory.systemTemp.createTempSync('sync-error-test-');
    addTearDown(() {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } on Object {
        // Windows 清理失败忽略
      }
    });
    final sync = GitSyncService();
    await expectLater(
      sync.checkRemote(repoDir: dir),
      throwsA(
        isA<SyncException>().having(
          (e) => e.message,
          'message',
          contains('无法打开本地仓库'),
        ),
      ),
    );
    await expectLater(
      sync.listBranches(repoDir: dir),
      throwsA(
        isA<SyncException>().having(
          (e) => e.message,
          'message',
          contains('无法打开本地仓库'),
        ),
      ),
    );
    await expectLater(
      sync.switchBranch(repoDir: dir, branch: '../bad'),
      throwsA(
        isA<SyncException>().having((e) => e.message, 'message', '分支名不合法'),
      ),
    );
  });
}
