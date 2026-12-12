import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:nrfacil/core/theme/app_spacing.dart';
import 'package:nrfacil/core/models/manifest.dart';
import 'package:nrfacil/core/services/compliance_service.dart';
import 'package:nrfacil/features/onboarding/controllers/onboarding_controller.dart';
import 'package:nrfacil/features/onboarding/onboarding_copy.dart';

/// Onboarding em tela cheia (valor offline → segmento → downloads).
class OnboardingPage extends GetView<OnboardingController> {
  const OnboardingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Obx(() {
          return switch (controller.pageIndex.value) {
            OnboardingController.pageWelcome => _WelcomeStep(
              onNext: controller.goNextFromWelcome,
            ),
            OnboardingController.pageSegment => _SegmentStep(
              segments: controller.segments,
              selectedId: controller.segmentoIdSelected.value,
              onSelected: (id) => controller.segmentoIdSelected.value = id,
              onSkip: controller.skipSegment,
              onNext: controller.goNextFromSegment,
            ),
            _ => _DownloadsStep(
              entries: controller.suggestedEntries,
              selectedIds: controller.selectedNrIds,
              isDownloading: controller.isDownloading.value,
              onToggle: controller.toggleNrSelection,
              onSkip: controller.finishWithoutDownloads,
              onDownload: controller.downloadSelectedAndFinish,
            ),
          };
        }),
      ),
    );
  }
}

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep({required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return _StepShell(
      icon: Icons.cloud_download_outlined,
      title: OnboardingCopy.welcomeTitle,
      body: OnboardingCopy.welcomeBody,
      primaryLabel: OnboardingCopy.next,
      onPrimary: onNext,
    );
  }
}

class _SegmentStep extends StatelessWidget {
  const _SegmentStep({
    required this.segments,
    required this.selectedId,
    required this.onSelected,
    required this.onSkip,
    required this.onNext,
  });

  final List<Segment> segments;
  final String? selectedId;
  final ValueChanged<String?> onSelected;
  final VoidCallback onSkip;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          Icon(
            Icons.work_outline,
            size: 64,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            OnboardingCopy.segmentTitle,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            OnboardingCopy.segmentBody,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xl),
          DropdownMenu<String>(
            initialSelection: selectedId?.isEmpty == true ? null : selectedId,
            label: const Text('Segmento'),
            expandedInsets: EdgeInsets.zero,
            dropdownMenuEntries: [
              for (final segment in segments)
                DropdownMenuEntry(value: segment.id, label: segment.label),
            ],
            onSelected: onSelected,
          ),
          const Spacer(),
          Row(
            children: [
              TextButton(
                onPressed: onSkip,
                child: const Text(OnboardingCopy.skip),
              ),
              const Spacer(),
              FilledButton(
                onPressed: onNext,
                child: const Text(OnboardingCopy.next),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DownloadsStep extends StatelessWidget {
  const _DownloadsStep({
    required this.entries,
    required this.selectedIds,
    required this.isDownloading,
    required this.onToggle,
    required this.onSkip,
    required this.onDownload,
  });

  final List<ManifestEntry> entries;
  final Set<String> selectedIds;
  final bool isDownloading;
  final void Function(String nrId, bool selected) onToggle;
  final VoidCallback onSkip;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            OnboardingCopy.downloadsTitle,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            OnboardingCopy.downloadsBody,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Expanded(
            child: ListView.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                final nrId = entry.id;
                final label = entry.nrLabel;
                final title = entry.title;
                final selected = selectedIds.contains(nrId);
                return CheckboxListTile(
                  value: selected,
                  onChanged: isDownloading
                      ? null
                      : (v) => onToggle(nrId, v ?? false),
                  title: Text(label),
                  subtitle: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              },
            ),
          ),
          if (isDownloading)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.md),
              child: LinearProgressIndicator(),
            ),
          TextButton(
            onPressed: isDownloading ? null : onSkip,
            child: const Text(OnboardingCopy.startWithoutDownload),
          ),
          FilledButton(
            onPressed: isDownloading ? null : onDownload,
            child: Text(
              isDownloading
                  ? OnboardingCopy.downloading
                  : OnboardingCopy.downloadAndStart,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepShell extends StatelessWidget {
  const _StepShell({
    required this.icon,
    required this.title,
    required this.body,
    required this.primaryLabel,
    required this.onPrimary,
  });

  final IconData icon;
  final String title;
  final String body;
  final String primaryLabel;
  final VoidCallback onPrimary;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          Icon(icon, size: 64, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: AppSpacing.lg),
          Text(
            title,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            body,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const Spacer(),
          FilledButton(onPressed: onPrimary, child: Text(primaryLabel)),
        ],
      ),
    );
  }
}
