import 'package:flutter/foundation.dart';

/// Capabilities the user can explicitly grant to the AI assistant agent.
///
/// Every permission defaults to off. Tools that require a permission are
/// omitted from the agent prompt and refused by the local toolbox when the
/// permission is not granted, even if the model tries to call them.
enum AiPermission { metaWrite, localWrite, diagnosticsRead }

/// Immutable snapshot of the assistant's granted permissions.
@immutable
class AiPermissions {
  const AiPermissions({
    this.metaWrite = false,
    this.localWrite = false,
    this.diagnosticsRead = false,
  });

  final bool metaWrite;
  final bool localWrite;
  final bool diagnosticsRead;

  bool allows(AiPermission permission) => switch (permission) {
    AiPermission.metaWrite => metaWrite,
    AiPermission.localWrite => localWrite,
    AiPermission.diagnosticsRead => diagnosticsRead,
  };

  bool get anyLibraryAccess => metaWrite || localWrite;

  bool get any => metaWrite || localWrite || diagnosticsRead;

  @override
  bool operator ==(Object other) =>
      other is AiPermissions &&
      other.metaWrite == metaWrite &&
      other.localWrite == localWrite &&
      other.diagnosticsRead == diagnosticsRead;

  @override
  int get hashCode => Object.hash(metaWrite, localWrite, diagnosticsRead);

  @override
  String toString() =>
      'AiPermissions(metaWrite: $metaWrite, localWrite: $localWrite, '
      'diagnosticsRead: $diagnosticsRead)';
}
