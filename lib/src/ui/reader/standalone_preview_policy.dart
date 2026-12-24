/// 独立 HTML/SVG 预览页面导航后的处理方式。
enum StandalonePreviewNavigation { allow, block, openExternal }

/// 预览页 CSP：默认完全禁用脚本与外部网络；用户显式允许本文件脚本后，
/// 仅放开同源/内联脚本，仍然禁止 iframe、对象嵌入、表单提交与外部资源。
String standalonePreviewCsp({required bool allowScripts}) {
  if (allowScripts) {
    return "default-src 'self' data: blob:; "
        "script-src 'self' 'unsafe-inline' 'unsafe-eval' blob:; "
        "style-src 'self' 'unsafe-inline' blob:; "
        "img-src 'self' data: blob:; media-src 'self' data: blob:; "
        "font-src 'self' data:; connect-src 'self'; frame-src 'none'; "
        "object-src 'none'; base-uri 'self'; form-action 'none'";
  }
  return "default-src 'none'; script-src 'none'; "
      "style-src 'self' 'unsafe-inline'; "
      "img-src 'self' data: blob:; media-src 'self' data: blob:; "
      "font-src 'self' data:; connect-src 'none'; frame-src 'none'; "
      "object-src 'none'; base-uri 'self'; form-action 'none'";
}

/// 判断一次导航请求：主框架只允许留在当前预览根内；外部 http/https/
/// mailto/tel 链接交给系统浏览器/应用打开；子框架与未知 scheme 一律拦截。
StandalonePreviewNavigation standalonePreviewNavigation(
  Uri request, {
  required Uri previewRoot,
  required bool isMainFrame,
}) {
  if (!isMainFrame) return StandalonePreviewNavigation.block;
  final sameOrigin =
      request.scheme == previewRoot.scheme &&
      request.host == previewRoot.host &&
      request.port == previewRoot.port;
  if (sameOrigin) {
    final rootPath = previewRoot.path.endsWith('/')
        ? previewRoot.path
        : '${previewRoot.path}/';
    if (!request.path.startsWith(rootPath)) {
      return StandalonePreviewNavigation.block;
    }
    final rootSegments = previewRoot.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final requestSegments = request.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (requestSegments.length < rootSegments.length) {
      return StandalonePreviewNavigation.block;
    }
    for (var i = 0; i < rootSegments.length; i++) {
      if (requestSegments[i] != rootSegments[i]) {
        return StandalonePreviewNavigation.block;
      }
    }
    for (final segment in requestSegments.skip(rootSegments.length)) {
      if (segment == '.' ||
          segment == '..' ||
          segment.contains('/') ||
          segment.contains('\\')) {
        return StandalonePreviewNavigation.block;
      }
    }
    return StandalonePreviewNavigation.allow;
  }
  const externalSchemes = {'http', 'https', 'mailto', 'tel'};
  return externalSchemes.contains(request.scheme)
      ? StandalonePreviewNavigation.openExternal
      : StandalonePreviewNavigation.block;
}
