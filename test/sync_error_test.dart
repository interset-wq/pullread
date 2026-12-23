import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/reader.dart';
import 'package:pullread/src/i18n/app_strings.dart';

void main() {
  group('GitSyncService.friendlyErrorMessage', () {
    test('转换为可行动的中文提示', () {
      expect(
        GitSyncService.friendlyErrorMessage(
          "Exception: reference 'refs/heads/master' not found",
          strings: AppStrings.zh,
        ),
        contains('仓库是空的'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'No space left on device',
          strings: AppStrings.zh,
        ),
        contains('存储空间不足'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'unsupported URL protocol',
          strings: AppStrings.zh,
        ),
        contains('仓库地址格式不受支持'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'authentication required but no callback set',
          strings: AppStrings.zh,
        ),
        contains('无法访问仓库'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'repository not found',
          strings: AppStrings.zh,
        ),
        contains('远端仓库不存在或为私有仓库'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'failed to connect: connection reset',
          strings: AppStrings.zh,
        ),
        contains('网络连接失败'),
      );
      expect(
        GitSyncService.friendlyErrorMessage(
          'could not find repository at path',
          strings: AppStrings.zh,
        ),
        contains('无法打开本地仓库'),
      );
    });

    test('默认输出英文提示', () {
      expect(
        GitSyncService.friendlyErrorMessage('authentication required'),
        contains('Could not access repository'),
      );
      expect(
        GitSyncService.friendlyErrorMessage('   '),
        contains('unknown error'),
      );
    });

    test('未知错误保留原文并截断超长内容', () {
      expect(GitSyncService.friendlyErrorMessage('Exception: weird'), 'weird');
      expect(
        GitSyncService.friendlyErrorMessage('   ', strings: AppStrings.zh),
        contains('未知错误'),
      );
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
      sync.checkRemote(repoDir: dir, strings: AppStrings.zh),
      throwsA(
        isA<SyncException>().having(
          (e) => e.message,
          'message',
          contains('无法打开本地仓库'),
        ),
      ),
    );
    await expectLater(
      sync.listBranches(repoDir: dir, strings: AppStrings.zh),
      throwsA(
        isA<SyncException>().having(
          (e) => e.message,
          'message',
          contains('无法打开本地仓库'),
        ),
      ),
    );
    await expectLater(
      sync.switchBranch(repoDir: dir, branch: '../bad', strings: AppStrings.zh),
      throwsA(
        isA<SyncException>().having((e) => e.message, 'message', '分支名不合法'),
      ),
    );
    await expectLater(
      sync.switchBranch(repoDir: dir, branch: '../bad'),
      throwsA(
        isA<SyncException>().having(
          (e) => e.message,
          'message',
          'Invalid branch name',
        ),
      ),
    );
  });
}
