import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:nrfacil/core/constants/e2e_semantics_ids.dart';
import 'package:nrfacil/core/models/manifest.dart';
import 'package:nrfacil/core/services/content_service.dart';
import 'package:nrfacil/core/utils/user_messages.dart';
import 'package:nrfacil/core/widgets/app_filter_chip.dart';
import 'package:nrfacil/core/widgets/empty_state.dart';
import 'package:nrfacil/core/widgets/shimmer_placeholders.dart';
import 'package:nrfacil/features/home/controllers/normas_controller.dart';
import 'package:nrfacil/features/home/views/widgets/continuar_leitura_section.dart';
import 'package:nrfacil/features/home/views/widgets/normas_list_header.dart';
import 'package:nrfacil/features/home/views/widgets/pending_updates_section.dart';
import 'package:nrfacil/features/home/views/widgets/nr_list_tile.dart';
import 'package:nrfacil/features/reader/utils/reader_navigation.dart';
import 'package:nrfacil/features/reader/views/revoked_nr_page.dart';
import 'package:nrfacil/core/services/analytics_service.dart';
import 'package:nrfacil/features/onboarding/controllers/onboarding_activation_controller.dart';
import 'package:nrfacil/features/onboarding/views/widgets/favorite_tooltip_banner.dart';

/// Aba "Normas" — lista completa de NRs com busca e filtros.
class NormasTab extends StatelessWidget {
  const NormasTab({super.key});

  @override
  Widget build(BuildContext context) {
    final contentService = Get.find<ContentService>();
    final normasController = Get.find<NormasController>();
    final activation = Get.find<OnboardingActivationController>();

    return Obx(() {
      activation.showFavoriteTooltip.value;
      final coachmarkNrId = activation.showFavoriteTooltip.value
          ? activation.favoriteCoachmarkNrId.value
          : null;
      if (contentService.isManifestLoading) {
        return const NormasTabShimmer();
      }

      final manifest = contentService.manifest.value;
      final syncError = contentService.lastError.value;
      final hasManifest = manifest != null && manifest.nrs.isNotEmpty;

      if (!hasManifest) {
        final isOfflineNoCache =
            syncError == UserMessages.noNetworkNoLocal || syncError != null;

        return EmptyState(
          icon: isOfflineNoCache ? Icons.cloud_off : Icons.error_outline,
          title: isOfflineNoCache ? 'Sem conexão' : 'Erro ao carregar normas',
          body:
              syncError ??
              'Não foi possível carregar as normas. Tente novamente.',
          actions: [
            AppFilterChip(
              label: 'Tentar novamente',
              icon: Icons.refresh,
              onTap: () => contentService.syncMetadata(),
            ),
          ],
        );
      }

      final entries = normasController.filteredEntries;

      if (entries.isEmpty) {
        return CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: NormasListHeader()),
            const SliverToBoxAdapter(child: PendingUpdatesSection()),
            const SliverToBoxAdapter(child: ContinuarLeituraSection()),
            SliverFillRemaining(
              child: Semantics(
                identifier: HomeSemanticsIds.emptyNormasState,
                child: EmptyState(
                  icon: Icons.search_off,
                  title: 'Nenhuma norma encontrada',
                  body: 'Tente outro termo ou filtro.',
                ),
              ),
            ),
          ],
        );
      }

      return CustomScrollView(
        slivers: [
          if (activation.showFavoriteTooltip.value)
            SliverToBoxAdapter(
              child: FavoriteTooltipBanner(
                onDismiss: () =>
                    unawaited(activation.dismissFavoriteTooltip()),
              ),
            ),
          const SliverToBoxAdapter(child: NormasListHeader()),
          const SliverToBoxAdapter(child: PendingUpdatesSection()),
          const SliverToBoxAdapter(child: ContinuarLeituraSection()),
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final entry = entries[index];
              return Semantics(
                identifier: HomeSemanticsIds.nrTile(entry.id),
                child: ReactiveNrListTile(
                  key: ValueKey(entry.id),
                  nrEntry: entry,
                  contentService: contentService,
                  isRevoked: entry.isRevoked,
                  highlightFavoriteCoachmark: entry.id == coachmarkNrId,
                  onTap: () => _openNr(entry),
                ),
              );
            }, childCount: entries.length),
          ),
        ],
      );
    });
  }

  void _openNr(ManifestEntry entry) {
    if (entry.isRevoked) {
      unawaited(
        AnalyticsService.maybe?.logScreen(AnalyticsService.screenRevokedNr),
      );
      Get.to(() => RevokedNrPage(entry: entry));
      return;
    }
    ReaderNavigation.open(
      nrId: entry.id,
      source: AnalyticsService.sourceNormas,
    );
  }
}
