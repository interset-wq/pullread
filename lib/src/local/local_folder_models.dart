part of 'local_folder_service.dart';

/// 一条本地文件夹记录。
/// [uri] 在 Android 上是 SAF tree URI（content://…，授权一次持久化），
/// 在 iOS 与桌面端是用户选中的目录绝对路径。
class LocalFolder {
  const LocalFolder({required this.uri, required this.name, this.bookmark});

  final String uri;
  final String name;

  /// iOS 的 security-scoped bookmark（base64）。Android/桌面为 null。
  ///
  /// 路径本身在 iOS 沙盒里无法长期访问；书签才是真正的授权凭证，应用
  /// 重启后靠它重新拿到读写权限。
  final String? bookmark;

  /// 由仓库“转为本地文件夹”生成的托管目录：没有外部源，不参与同步。
  bool get isManaged => uri.startsWith('managed://');

  /// 持久化编码 `uri||name[||bookmark]`。
  /// URI 与 base64 书签都不含 `||`，可安全切分；旧记录只有前两段。
  static LocalFolder decode(String s) {
    final parts = s.split('||');
    if (parts.length < 2) return LocalFolder(uri: s, name: s);
    return LocalFolder(
      uri: parts[0],
      name: parts[1],
      bookmark: parts.length > 2 && parts[2].isNotEmpty ? parts[2] : null,
    );
  }

  String encode() =>
      bookmark == null ? '$uri||$name' : '$uri||$name||$bookmark';

  LocalFolderGrant toGrant() =>
      LocalFolderGrant(uri: uri, name: name, bookmark: bookmark);

  static LocalFolder fromGrant(LocalFolderGrant grant) =>
      LocalFolder(uri: grant.uri, name: grant.name, bookmark: grant.bookmark);
}

/// 新建/重命名本地笔记的结果。
class LocalNoteResult {
  const LocalNoteResult({
    this.mirrorOk = false,
    this.sourceOk = false,
    this.pending = false,
    this.error,
  });

  /// 镜像侧是否已成功创建/重命名。
  final bool mirrorOk;

  /// 原文件夹（SAF / 路径）是否已同步成功。
  final bool sourceOk;

  /// 镜像成功但原文件夹失败，且已记入待写回队列（新建场景）。
  final bool pending;

  final String? error;

  bool get ok => mirrorOk && sourceOk;
}
