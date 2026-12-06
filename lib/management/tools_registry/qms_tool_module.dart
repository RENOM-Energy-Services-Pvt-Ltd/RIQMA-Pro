import 'package:flutter/widgets.dart';

import '../../core/auth/user_session_provider.dart';

/// Extensible plugin contract for future QMS tools in [QmsToolsTab].
abstract class QmsToolModule {
  /// Unique tool identifier.
  String get id;

  /// Display title shown once the tool is active.
  String get title;

  /// Short subtitle describing the tool.
  String get subtitle;

  /// Roles permitted to launch this tool.
  Set<AppUserRole> get allowedRoles;

  /// Builds the tool screen when tapped.
  WidgetBuilder get builder;
}

/// Registry of active QMS tools (intentionally empty until future tools are added).
const List<QmsToolModule> kRegisteredQmsTools = <QmsToolModule>[];
