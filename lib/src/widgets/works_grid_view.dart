import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../../l10n/app_localizations.dart';
import '../models/work.dart';
import '../providers/works_provider.dart';
import '../utils/responsive_grid_helper.dart';
import '../utils/scroll_optimization.dart';
import 'content_access_gate.dart';
import 'enhanced_work_card.dart';

class WorksGridView extends StatelessWidget {
  final List<Work> works;
  final LayoutType layoutType;
  final ScrollController? scrollController;
  final bool isLoading;
  final bool showEndMessage;
  final Widget? paginationWidget;

  const WorksGridView({
    super.key,
    required this.works,
    required this.layoutType,
    this.scrollController,
    this.isLoading = false,
    this.showEndMessage = false,
    this.paginationWidget,
  });

  @override
  Widget build(BuildContext context) {
    // Drop works hidden by the audience mode so the grid has no empty cells.
    final visible =
        works.where((w) => ContentAccessGate.permits(context, w.age)).toList();
    if (visible.length != works.length) {
      return WorksGridView(
        works: visible,
        layoutType: layoutType,
        scrollController: scrollController,
        isLoading: isLoading,
        showEndMessage: showEndMessage,
        paginationWidget: paginationWidget,
      );
    }
    final size = MediaQuery.of(context).size;
    final orientation = MediaQuery.orientationOf(context);

    switch (layoutType) {
      case LayoutType.bigGrid:
        return _buildGridView(
          context,
          crossAxisCount:
              ResponsiveGridHelper.getBigGridCrossAxisCountForSize(size, orientation),
        );
      case LayoutType.smallGrid:
        return _buildGridView(
          context,
          crossAxisCount:
              ResponsiveGridHelper.getSmallGridCrossAxisCountForOrientation(orientation),
        );
      case LayoutType.list:
        return _buildListView(context);
    }
  }

  Widget _buildGridView(BuildContext context, {required int crossAxisCount}) {
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    final spacing = isLandscape ? 24.0 : 8.0;
    final padding = isLandscape ? 24.0 : 8.0;

    return CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: ScrollOptimization.cacheExtent, controller: scrollController,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.all(padding),
          sliver: SliverMasonryGrid.count(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            childCount: works.length + (isLoading ? 1 : 0),
            itemBuilder: (context, index) {
              if (isLoading && index == works.length) {
                return const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                );
              }

              final work = works[index];
              return RepaintBoundary(
                child: EnhancedWorkCard(
                  key: ValueKey(work.id),
                  work: work,
                  crossAxisCount: crossAxisCount,
                ),
              );
            },
          ),
        ),

        if (showEndMessage)
          SliverToBoxAdapter(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    S.of(context).reachedEnd,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),

        if (paginationWidget != null)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padding, spacing, padding, 24),
            sliver: SliverToBoxAdapter(
              child: paginationWidget!,
            ),
          ),
      ],
    );
  }

  Widget _buildListView(BuildContext context) {
    return CustomScrollView(
      // ignore: deprecated_member_use
      cacheExtent: ScrollOptimization.cacheExtent, controller: scrollController,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(8),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                if (isLoading && index == works.length) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  );
                }

                if (showEndMessage && index == works.length) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 24, horizontal: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          S.of(context).reachedEnd,
                          style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final work = works[index];
                return RepaintBoundary(
                  child: EnhancedWorkCard(
                    key: ValueKey(work.id),
                    work: work,
                    crossAxisCount: 1,
                  ),
                );
              },
              childCount: works.length +
                  (isLoading ? 1 : 0) +
                  (showEndMessage ? 1 : 0),
            ),
          ),
        ),

        if (paginationWidget != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
            sliver: SliverToBoxAdapter(
              child: paginationWidget!,
            ),
          ),
      ],
    );
  }
}