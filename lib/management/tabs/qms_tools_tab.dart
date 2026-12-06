import 'package:flutter/material.dart';

import '../../core/auth/user_session_provider.dart';
import '../../core/design/app_design_tokens.dart';
import '../../core/design/clean_widgets.dart';
import '../tools_registry/qms_tool_module.dart';

/// Clean blank placeholder screen for future QMS tools (mirrors Auditor Statistics screen).
class QmsToolsTab extends StatelessWidget {
  /// Active user session for role-gated future tools.
  final UserSession session;

  /// Creates a [QmsToolsTab].
  const QmsToolsTab({
    required this.session,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final availableTools = kRegisteredQmsTools
        .where((tool) => tool.allowedRoles.contains(session.role))
        .toList();

    if (availableTools.isEmpty) {
      return Scaffold(
        backgroundColor: AppDesignTokens.canvas(context),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
              decoration: BoxDecoration(
                color: AppDesignTokens.cardSurface(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppDesignTokens.hairlineBorder(context),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CleanStatusPill(
                    label: 'QMS TOOLS',
                    tone: CleanBadgeTone.info,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Coming Soon',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: AppDesignTokens.primaryText(context),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Additional Quality Management System tools will be available here in upcoming releases.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: AppDesignTokens.mutedText(context),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const CleanStatusPill(
                    label: 'IN DEVELOPMENT',
                    tone: CleanBadgeTone.neutral,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppDesignTokens.canvas(context),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        itemCount: availableTools.length + 1,
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == 0) {
            return const CleanSectionHeader(title: 'QMS Tools');
          }
          final tool = availableTools[index - 1];
          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: tool.builder),
                );
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppDesignTokens.cardSurface(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppDesignTokens.hairlineBorder(context),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tool.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppDesignTokens.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tool.subtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppDesignTokens.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
