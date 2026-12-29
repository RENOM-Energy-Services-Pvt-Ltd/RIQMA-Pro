import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/audit_nc_id_service.dart';
import '../../widgets/renom_loading_indicator.dart';
import '../models/oms_nc_item.dart';
import '../models/oms_user_profile.dart';
import '../services/oms_nc_repository.dart';
import '../widgets/oms_category_card.dart';
import '../widgets/oms_page_route.dart';
import 'oms_nc_sub_categories_screen.dart';

/// Main Category 2-column grid for a turbine's NCs (mirrors Auditor UI).
class OmsNcMainCategoriesScreen extends StatefulWidget {
  final OmsUserProfile userProfile;
  final String site;
  final String turbine;
  final List<OmsNcItem> initialItems;
  final bool Function(OmsNcItem item)? itemPredicate;

  const OmsNcMainCategoriesScreen({
    required this.userProfile,
    required this.site,
    required this.turbine,
    required this.initialItems,
    this.itemPredicate,
    super.key,
  });

  @override
  State<OmsNcMainCategoriesScreen> createState() =>
      _OmsNcMainCategoriesScreenState();
}

class _OmsNcMainCategoriesScreenState extends State<OmsNcMainCategoriesScreen> {
  late Stream<OmsNcFeedSnapshot> _feedStream;
  bool _isOpeningCategory = false;

  @override
  void initState() {
    super.initState();
    _feedStream = OmsNcRepository.instance.watchNcFeed(widget.userProfile);
  }

  @override
  void didUpdateWidget(covariant OmsNcMainCategoriesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldP = oldWidget.userProfile;
    final newP = widget.userProfile;
    if (oldP.uid != newP.uid ||
        oldP.role != newP.role ||
        oldP.assignedState != newP.assignedState ||
        oldP.assignedStateId != newP.assignedStateId ||
        oldP.assignedSites.join(',') != newP.assignedSites.join(',') ||
        oldP.assignedSiteIds.join(',') != newP.assignedSiteIds.join(',')) {
      _feedStream = OmsNcRepository.instance.watchNcFeed(widget.userProfile);
    }
  }

  List<OmsNcItem> _scopeItems(List<OmsNcItem> all) {
    return all.where((item) {
      if (item.site != widget.site || item.turbine != widget.turbine) {
        return false;
      }
      if (widget.itemPredicate != null && !widget.itemPredicate!(item)) {
        return false;
      }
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
                  widget.turbine,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  widget.site,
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
        stream: _feedStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'Unable to load NC categories. Please go back and retry.',
              ),
            );
          }
          if (!snapshot.hasData && widget.initialItems.isEmpty) {
            return const Center(
              child: RenomLoadingIndicator(size: 42),
            );
          }

          final scoped = snapshot.hasData
              ? _scopeItems(snapshot.data!.items)
              : widget.initialItems;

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
                      'No NCs in this view',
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
            final cat =
                item.mainCategory.isNotEmpty ? item.mainCategory : 'General';
            groups.putIfAbsent(cat, () => []).add(item);
          }

          final entries = groups.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key));

          return GridView.builder(
            padding: EdgeInsets.fromLTRB(
              16.0,
              16.0,
              16.0,
              16.0 + MediaQuery.paddingOf(context).bottom,
            ),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              mainAxisExtent: 118,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final catName = entries[index].key;
              final list = entries[index].value;
              final closedCount = list.where((i) => i.stage.isClosed).length;
              final cfCount = list.where((i) => i.severity == 'CF').length;
              final mcfCount = list.where((i) => i.severity == 'MCF').length;
              final aobsCount = list.where((i) => i.severity == 'Aobs').length;
              final hasOpen = list.any((i) => i.stage.canEngineerAct);

              return OmsCategoryCard(
                title: catName,
                total: list.length,
                closedCount: closedCount,
                cfCount: cfCount,
                mcfCount: mcfCount,
                aobsCount: aobsCount,
                hasOpenOrRework: hasOpen,
                onTap: () async {
                  if (_isOpeningCategory) return;
                  _isOpeningCategory = true;
                  try {
                    await RenomLoadingOverlay.showFor(
                      context,
                      message: 'Loading $catName...',
                    );
                    if (!context.mounted) return;
                    await Navigator.of(context).push(
                      OmsPageRoute<void>(
                        builder: (_) => OmsNcSubCategoriesScreen(
                          userProfile: widget.userProfile,
                          site: widget.site,
                          turbine: widget.turbine,
                          mainCategory: catName,
                          initialItems: list,
                          itemPredicate: widget.itemPredicate,
                        ),
                      ),
                    );
                  } finally {
                    _isOpeningCategory = false;
                  }
                },
              );
            },
          );
        },
      ),
    );
  }
}
