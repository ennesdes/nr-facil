import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:nrfacil/core/constants/e2e_semantics_ids.dart';
import 'package:nrfacil/core/theme/app_spacing.dart';
import 'package:nrfacil/core/widgets/empty_state.dart';
import 'package:nrfacil/core/widgets/shimmer_placeholders.dart';
import 'package:nrfacil/features/reader/utils/reader_navigation.dart';
import 'package:nrfacil/features/search/controllers/search_screen_controller.dart';
import 'package:nrfacil/features/search/views/widgets/search_result_tile.dart';
import 'package:nrfacil/core/services/analytics_service.dart';
import 'package:nrfacil/core/services/content_service.dart';
import 'package:nrfacil/core/widgets/app_filter_chip.dart';
import 'package:nrfacil/core/widgets/app_snackbar.dart';
import 'package:nrfacil/features/onboarding/controllers/onboarding_activation_controller.dart';
import 'package:nrfacil/features/onboarding/onboarding_copy.dart';

/// Aba de busca full-text — corpo sem Scaffold (embutida na HomePage).
class SearchTab extends StatefulWidget {
  /// Quando true, o campo de busca recebe foco (aba Buscar ativa).
  final bool isActive;

  const SearchTab({this.isActive = false, super.key});

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final _focusNode = FocusNode();

  SearchScreenController get _controller => Get.find<SearchScreenController>();

  @override
  void didUpdateWidget(SearchTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _downloadPopularNr(String nrId, String nrLabel) async {
    unawaited(AnalyticsService.maybe?.logSearchEmptyDownloadCta(nrId));
    final contentService = Get.find<ContentService>();
    if (contentService.isNrFullyCached(nrId)) {
      AppSnackbar.showInfo(
        title: 'Já disponível offline',
        message: '$nrLabel já está salva neste aparelho.',
      );
      return;
    }
    final ok = await contentService.downloadNrIfNeeded(nrId);
    if (ok) {
      AppSnackbar.showSuccess(
        title: 'Download concluído',
        message: '$nrLabel disponível offline.',
      );
      return;
    }
    final error = contentService.lastError.value;
    if (error != null) {
      AppSnackbar.showError(title: 'Download', message: error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Semantics(
            identifier: HomeSemanticsIds.searchField,
            child: TextField(
              controller: _controller.queryController,
              focusNode: _focusNode,
              decoration: InputDecoration(
                hintText: 'Buscar em todas as normas...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: Obx(
                  () => _controller.query.value.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: _controller.clearSearch,
                        )
                      : const SizedBox.shrink(),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 12,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Obx(() {
            if (_controller.isIndexLoading.value) {
              return const SearchResultsShimmer();
            }

            if (!_controller.hasSearched.value) {
              final contentService = Get.find<ContentService>();
              contentService.manifest.value;
              contentService.nrAssetVersions.length;
              if (contentService.downloadedNrCount == 0) {
                final activation = Get.find<OnboardingActivationController>();
                final popular = activation.popularNrEntry;
                final nrId = popular?.id ?? activation.popularNrId;
                final nrLabel = popular?.nrLabel ?? 'NR-06';
                return EmptyState(
                  icon: Icons.cloud_download_outlined,
                  title: OnboardingCopy.searchNoDownloadsTitle,
                  body: OnboardingCopy.searchNoDownloadsBody,
                  actions: [
                    AppFilterChip(
                      label: OnboardingCopy.searchDownloadCta(nrLabel),
                      icon: Icons.download,
                      emphasized: true,
                      onTap: () => _downloadPopularNr(nrId, nrLabel),
                    ),
                  ],
                );
              }
              return const EmptyState(
                icon: Icons.search,
                title: 'Digite para buscar',
                body: 'Busque por número, título ou trecho normativo',
              );
            }

            if (_controller.isSearching.value) {
              return const SearchResultsShimmer();
            }

            if (_controller.results.isEmpty) {
              return const EmptyState(
                icon: Icons.not_interested,
                title: 'Nenhum resultado encontrado',
                body: 'Tente outro termo de busca',
              );
            }

            return ListView.builder(
              itemCount: _controller.results.length,
              itemBuilder: (context, index) {
                final result = _controller.results[index];
                return Semantics(
                  identifier: HomeSemanticsIds.searchResultTile(result.nrId),
                  child: SearchResultTile(
                    result: result,
                    searchQuery: _controller.query.value,
                    onTap: () {
                      // Sem isso, o pop do leitor restaura o foco do campo e
                      // o teclado reabre cobrindo resultados e bottom nav.
                      _focusNode.unfocus();
                      final chunk = result.chunk;
                      final query = _controller.query.value.trim();
                      final anchor =
                          chunk.isImageSearchResult &&
                              chunk.imageSrc != null &&
                              chunk.imageSrc!.isNotEmpty
                          ? 'img:${chunk.imageSrc}'
                          : chunk.heading;
                      ReaderNavigation.open(
                        nrId: result.nrId,
                        source: AnalyticsService.sourceBusca,
                        initialAnchor: anchor,
                        initialHighlightQuery: query.isEmpty ? null : query,
                      );
                    },
                  ),
                );
              },
            );
          }),
        ),
      ],
    );
  }
}
