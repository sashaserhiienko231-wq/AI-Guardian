import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/process_scanner.dart';

class ProcessSafetyPage extends ConsumerStatefulWidget {
  const ProcessSafetyPage({super.key});

  @override
  ConsumerState<ProcessSafetyPage> createState() => _ProcessSafetyPageState();
}

class _ProcessSafetyPageState extends ConsumerState<ProcessSafetyPage> {
  final TextEditingController _searchController = TextEditingController();
  ProcessScanReport? _report;
  String? _error;
  bool _scanning = false;
  bool _sortByPid = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _error = null;
      _report = null;
    });
    try {
      final result = await ref.read(processScannerProvider).scan();
      if (mounted) setState(() => _report = result);
    } on PlatformException {
      if (mounted) {
        setState(
          () => _error = AppStrings(ref.read(localeProvider)).processReadError,
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is UnsupportedError
              ? AppStrings(ref.read(localeProvider)).platformUnavailable
              : AppStrings(ref.read(localeProvider)).unexpectedError,
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(ref.watch(localeProvider));
    final scanner = ref.watch(processScannerProvider);

    return PageScaffold(
      title: strings.processSafety,
      subtitle: strings.processSubtitle,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SurfaceCard(
                accent: GuardianColors.cyan,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: GuardianColors.cyan,
                    ),
                    const SizedBox(width: GuardianSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          StatusBadge(
                            label: strings.windowsOnly,
                            color: GuardianColors.cyan,
                            icon: Icons.desktop_windows_outlined,
                          ),
                          const SizedBox(height: GuardianSpace.md),
                          Text(strings.processSafetyDisclosure),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!scanner.isSupported) ...[
                const SizedBox(height: GuardianSpace.lg),
                SurfaceCard(
                  child: ListTile(
                    leading: const Icon(Icons.desktop_windows_outlined),
                    title: Text(strings.platformUnavailable),
                  ),
                ),
              ] else ...[
                const SizedBox(height: GuardianSpace.lg),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _scanning ? null : _scan,
                    icon: _scanning
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.manage_search_rounded),
                    label: Text(
                      _scanning
                          ? strings.scanningProcesses
                          : strings.runProcessCheck,
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: GuardianSpace.lg),
                  _ProcessError(
                    message: _error!,
                    label: strings.retry,
                    onRetry: _scan,
                  ),
                ],
                if (_report case final report?) ...[
                  const SizedBox(height: GuardianSpace.xl),
                  if (report.findings.isEmpty)
                    SurfaceCard(
                      accent: GuardianColors.success,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.check_circle_outline_rounded,
                            color: GuardianColors.success,
                          ),
                          const SizedBox(width: GuardianSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  strings.noProcessesMatched,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: GuardianSpace.sm),
                                Text(strings.processNoGuarantee),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    SurfaceCard(
                      accent: GuardianColors.warning,
                      color: GuardianColors.warning.withValues(
                        alpha: Theme.of(context).brightness == Brightness.dark
                            ? 0.08
                            : 0.12,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: GuardianColors.warning,
                          ),
                          const SizedBox(width: GuardianSpace.md),
                          Expanded(
                            child: Text(
                              '${report.findings.length} ${strings.processesNeedReview}',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (report.unreadableProcesses > 0)
                            Text(
                              '${report.unreadableProcesses} ${strings.unreadableProcesses}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: GuardianSpace.md),
                    Text(
                      strings.processReviewAdvice,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: GuardianSpace.md),
                    _buildFindingTable(context, strings, report.findings),
                  ],
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFindingTable(
    BuildContext context,
    AppStrings strings,
    List<ProcessFinding> allFindings,
  ) {
    final query = _searchController.text.trim().toLowerCase();
    final findings =
        allFindings
            .where(
              (finding) =>
                  finding.name.toLowerCase().contains(query) ||
                  finding.processId.toString().contains(query) ||
                  finding.path.toLowerCase().contains(query),
            )
            .toList()
          ..sort(
            (left, right) => _sortByPid
                ? left.processId.compareTo(right.processId)
                : left.name.toLowerCase().compareTo(right.name.toLowerCase()),
          );
    return SurfaceCard(
      padding: const EdgeInsets.all(GuardianSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: strings.searchProcesses,
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: strings.cancel,
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
          const SizedBox(height: GuardianSpace.md),
          SectionHeading(
            strings.processResults,
            trailing: IconButton(
              tooltip: _sortByPid
                  ? strings.sortProcessesByName
                  : strings.sortProcessesById,
              onPressed: () => setState(() => _sortByPid = !_sortByPid),
              icon: const Icon(Icons.sort_by_alpha_rounded),
            ),
          ),
          if (findings.isEmpty)
            EmptyState(
              icon: Icons.search_off_rounded,
              title: strings.noProcessesMatching,
              message: strings.processReviewAdvice,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 680) {
                  return Column(
                    children: [
                      for (final finding in findings)
                        Padding(
                          padding: const EdgeInsets.only(top: GuardianSpace.sm),
                          child: _ProcessFindingCard(
                            finding: finding,
                            strings: strings,
                          ),
                        ),
                    ],
                  );
                }
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: [
                      DataColumn(label: Text(strings.processName)),
                      DataColumn(label: Text(strings.processId), numeric: true),
                      DataColumn(label: Text(strings.processPath)),
                      DataColumn(label: Text(strings.processSignal)),
                    ],
                    rows: [
                      for (final finding in findings)
                        DataRow(
                          cells: [
                            DataCell(SelectableText(finding.name)),
                            DataCell(SelectableText('${finding.processId}')),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 420,
                                ),
                                child: SelectableText(finding.path),
                              ),
                            ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 360,
                                ),
                                child: Text(strings.processFindingReason),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _ProcessFindingCard extends StatelessWidget {
  const _ProcessFindingCard({required this.finding, required this.strings});

  final ProcessFinding finding;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.all(GuardianSpace.md),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.running_with_errors_outlined,
          color: GuardianColors.warning,
        ),
        const SizedBox(width: GuardianSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                finding.name,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: GuardianSpace.xs),
              SelectableText('${strings.processId} ${finding.processId}'),
              if (finding.path.isNotEmpty) ...[
                const SizedBox(height: GuardianSpace.xs),
                SelectableText(finding.path),
              ],
              const SizedBox(height: GuardianSpace.xs),
              Text(strings.processFindingReason),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ProcessError extends StatelessWidget {
  const _ProcessError({
    required this.message,
    required this.label,
    required this.onRetry,
  });

  final String message;
  final String label;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    accent: GuardianColors.danger,
    child: Row(
      children: [
        const Icon(Icons.error_outline, color: GuardianColors.danger),
        const SizedBox(width: GuardianSpace.md),
        Expanded(child: Text(message)),
        TextButton(onPressed: onRetry, child: Text(label)),
      ],
    ),
  );
}
