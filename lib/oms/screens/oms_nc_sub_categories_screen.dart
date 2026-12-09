import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/audit_nc_id_service.dart';
import '../models/oms_nc_item.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';
import '../widgets/oms_category_card.dart';
import '../widgets/oms_page_route.dart';
import 'oms_nc_workspace_screen.dart';

/// Sub Category 2-column grid for a turbine + main category (mirrors Auditor UI).
class OmsNcSubCategoriesScreen extends StatelessWidget {
  final OmsUserProfile userProfile;
  final String site;
  final String turbine;
  final String mainCategory;
  final List<OmsNcItem> initialItems;
  final bool Function(OmsNcItem item)? itemPredicate;

  const OmsNcSubCategoriesScreen({
    required this.userProfile,
    required this.site,
    required this.turbine,
    required this.mainCategory,
    required this.initialItems,
    this.itemPredicate,
    super.key,
  });

  List<OmsNcItem> _scopeItems(List<OmsNcItem> all) {
    return all.where((item) {
      if (item.site != site || item.turbine != turbine) return false;
      final cat = item.mainCategory.isNotEmpty ? item.mainCategory : 'General';
      if (cat != mainCategory) return false;
      if (itemPredicate != null && !itemPredicate!(item)) return false;
      return true;
    }).toList()
      ..sort(
        (a, b) =>
            AuditNcIdService.compareNcIdsGlobal(a.ncUniqueId, b.ncUniqueId),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(48.0),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF00897B), Color(0xFF1565C0)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: AppBar(
            toolbarHeight: 48.0,
            backgroundColor: Colors.transparent,
            elevation: 0,
            systemOverlayStyle: const SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: Brightness.light,
              statusBarBrightness: Brightness.dark,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarIconBrightness: Brightness.dark,
            ),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  mainCategory,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '$site | $turbine',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
      body: StreamBuilder<OmsNcFeedSnapshot>(
        stream: OmsNcRepository.instance.watchNcFeed(userProfile),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'Unable to load sub-categories. Please go back and retry.',
              ),
            );
          }
          if (!snapshot.hasData && initialItems.isEmpty) {
            return const Center(
              child: CircularProgressIndicator(color: Color(0xFF00897B)),
            );
          }

          final scoped = snapshot.hasData
              ? _scopeItems(snapshot.data!.items)
              : initialItems;

          if (scoped.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 54,
                      color: const Color(0xFF10B981).withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No NCs in this sub-category',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final groups = <String, List<OmsNcItem>>{};
          for (final item in scoped) {
            final sub = item.subCategory.isNotEmpty
                ? item.subCategory
                : mainCategory;
            groups.putIfAbsent(sub, () => []).add(item);
          }

          final entries = groups.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key));

          return GridView.builder(
            padding: const EdgeInsets.all(16.0),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              mainAxisExtent: 118,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final subName = entries[index].key;
              final list = entries[index].value;
              final closedCount =
                  list.where((i) => i.stage.isClosed).length;
              final cfCount = list.where((i) => i.severity == 'CF').length;
              final mcfCount = list.where((i) => i.severity == 'MCF').length;
              final aobsCount = list.where((i) => i.severity == 'Aobs').length;
              final hasOpen =
                  list.any((i) => i.stage.canEngineerAct);

              return OmsCategoryCard(
                title: subName,
                total: list.length,
                closedCount: closedCount,
                cfCount: cfCount,
                mcfCount: mcfCount,
                aobsCount: aobsCount,
                hasOpenOrRework: hasOpen,
                onTap: () {
                  Navigator.of(context).push(
                    OmsPageRoute<void>(
                      builder: (_) => OmsNcWorkspaceScreen(
                        items: list,
                        userProfile: userProfile,
                        titleOverride: '$site | $turbine',
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
