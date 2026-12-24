import 'package:flutter/services.dart';

/// 平台查看器打开二进制文件的结果。
enum ArtifactOpenStatus { opened, noViewer, unsupported, failed }

class ArtifactOpenResult {
  const ArtifactOpenResult(this.status, {this.error});

  final ArtifactOpenStatus status;
  final String? error;
}

const MethodChannel _artifactChannel = MethodChannel('pullread/artifact');

/// 请求原生平台用系统查看器打开 [path]（Android Intent / iOS QuickLook）。
///
/// 文件先复制到应用缓存并通过 FileProvider / QuickLook 只读分享，仓库
/// 原文件不会被修改；系统没有可用查看器时返回 [ArtifactOpenStatus.noViewer]，
/// 由页面回退到十六进制预览。
Future<ArtifactOpenResult> openArtifactWithSystemViewer({
  required String path,
  required String fileName,
  required String mimeType,
}) async {
  try {
    final opened = await _artifactChannel.invokeMethod<bool>('open', {
      'path': path,
      'fileName': fileName,
      'mimeType': mimeType,
    });
    if (opened == true) {
      return const ArtifactOpenResult(ArtifactOpenStatus.opened);
    }
    return const ArtifactOpenResult(ArtifactOpenStatus.failed);
  } on MissingPluginException {
    return const ArtifactOpenResult(ArtifactOpenStatus.unsupported);
  } on PlatformException catch (e) {
    if (e.code == 'no_handler') {
      return const ArtifactOpenResult(ArtifactOpenStatus.noViewer);
    }
    return ArtifactOpenResult(ArtifactOpenStatus.failed, error: e.message);
  } on Object catch (e) {
    return ArtifactOpenResult(ArtifactOpenStatus.failed, error: e.toString());
  }
}
