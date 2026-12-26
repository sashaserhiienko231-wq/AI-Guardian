import 'package:flutter/material.dart';

import '../app/design_system.dart';
import '../app/strings.dart';
import '../services/process_scanner.dart';
import 'shared_widgets.dart';

/// The checked programs with a search, a filter and sortable columns.
class ProcessTable extends StatefulWidget {
  const ProcessTable({
    super.key,
    required this.processes,
    required this.strings,
  });

  final List<RunningProcess> processes;
  final AppStrings strings;

  @override
  State<ProcessTable> createState() => _ProcessTableState();
}

class _ProcessTableState extends State<ProcessTable> {
  final _search = TextEditingController();
  bool _suspiciousOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<RunningProcess> get _visible {
    final query = _search.text.trim().toLowerCase();
    return [
      for (final process in widget.processes)
        if (!_suspiciousOnly || process.isSuspicious)
          if (query.isEmpty ||
              process.path.toLowerCase().contains(query) ||
              process.name.toLowerCase().contains(query) ||
              '${process.processId}'.startsWith(query))
            process,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final visible = _visible;
    final filter = AppSegments<bool>(
      value: _suspiciousOnly,
      items: {
        false: (strings.processAll, null),
        true: (strings.processesSuspicious, null),
      },
      onChanged: (value) => setState(() => _suspiciousOnly = value),
    );
    final search = SearchField(
      controller: _search,
      hint: strings.processSearch,
      clearLabel: strings.clearSearch,
      onChanged: (_) => setState(() {}),
    );
    return SecurityCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(GuardianSpace.lg),
            child: LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth < 600
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        search,
                        const SizedBox(height: GuardianSpace.md),
                        filter,
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: search),
                        const SizedBox(width: GuardianSpace.lg),
                        filter,
                      ],
                    ),
            ),
          ),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: GuardianSpace.lg),
              child: EmptyState(
                compact: true,
                icon: _search.text.isEmpty
                    ? AppIcons.shieldCheck
                    : AppIcons.searchX,
                title: _search.text.isEmpty
                    ? strings.processClean
                    : strings.processNoMatch,
                message: _search.text.isEmpty
                    ? strings.processCleanText
                    : strings.processNoMatchText,
              ),
            )
          else
            AppDataTable<RunningProcess>(
              rows: visible,
              rowKey: (process) => ValueKey(process.processId),
              initialSort: 3,
              maximumHeight: (MediaQuery.sizeOf(context).height - 260).clamp(
                280,
                760,
              ),
              onOpen: (process) => _open(context, process),
              openLabel: (process) =>
                  '${process.name}, PID ${process.processId}, '
                  '${_riskLabel(process)}',
              columns: [
                AppColumn(
                  label: strings.processName,
                  flex: 2,
                  sort: (process) => process.name.toLowerCase(),
                  cell: (context, process) => Row(
                    children: [
                      Icon(
                        AppIcons.appWindow,
                        size: 16,
                        color: process.isSuspicious
                            ? process.level.tone.of(context)
                            : context.palette.faint,
                      ),
                      const SizedBox(width: GuardianSpace.md),
                      Flexible(
                        child: Text(
                          process.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall,
                        ),
                      ),
                    ],
                  ),
                ),
                AppColumn(
                  label: 'PID',
                  width: 64,
                  minimumWidth: 480,
                  numeric: true,
                  sort: (process) => process.processId,
                  cell: (context, process) => Text(
                    '${process.processId}',
                    style: context.text.bodyMedium?.digits.copyWith(
                      color: context.palette.muted,
                    ),
                  ),
                ),
                AppColumn(
                  label: strings.processLocation,
                  flex: 3,
                  minimumWidth: 640,
                  sort: (process) => process.folder.toLowerCase(),
                  cell: (context, process) =>
                      Text(process.folder, style: context.text.bodySmall?.mono),
                ),
                AppColumn(
                  label: strings.processState,
                  width: 132,
                  sort: (process) => process.level.index,
                  cell: (context, process) => StatusBadge(
                    label: _riskLabel(process),
                    tone: process.level.tone,
                    icon: process.isSuspicious
                        ? process.level.icon
                        : AppIcons.minus,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  String _riskLabel(RunningProcess process) => process.isSuspicious
      ? widget.strings.level(process.level)
      : widget.strings.processOrdinary;

  void _open(BuildContext context, RunningProcess process) {
    final strings = widget.strings;
    showGuardianPanel<void>(
      context,
      title: process.name,
      subtitle: 'PID ${process.processId}',
      closeLabel: strings.close,
      width: 560,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(strings.processLocation, style: context.text.labelMedium),
          const SizedBox(height: GuardianSpace.sm),
          InsetPanel(
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    process.path,
                    style: context.text.bodyMedium?.mono,
                  ),
                ),
                const SizedBox(width: GuardianSpace.sm),
                AppIconButton(
                  icon: AppIcons.copy,
                  tooltip: strings.copyPath,
                  onPressed: () =>
                      copyText(context, process.path, strings.copied),
                ),
              ],
            ),
          ),
          const SizedBox(height: GuardianSpace.lg),
          if (process.isSuspicious) ...[
            SectionHeader(
              strings.processWhy,
              trailing: StatusBadge(
                label: _riskLabel(process),
                tone: process.level.tone,
                icon: process.level.icon,
              ),
            ),
            const SizedBox(height: GuardianSpace.xs),
            for (final reason in process.reasons)
              ExplainedLine(
                icon: switch (reason) {
                  ProcessReason.writableLocation => AppIcons.folderOpen,
                  ProcessReason.systemNameElsewhere =>
                    AppIcons.fingerprintPattern,
                  ProcessReason.doubleExtension => AppIcons.fileWarning,
                },
                tone: process.level.tone,
                title: strings.processReason(reason),
              ),
            const SizedBox(height: GuardianSpace.md),
            NotificationCard(
              tone: Tone.neutral,
              icon: AppIcons.lightbulb,
              message: strings.processReviewAdvice,
            ),
          ] else
            NotificationCard(
              tone: Tone.neutral,
              icon: AppIcons.info,
              title: strings.processOrdinary,
              message: strings.processOrdinaryText,
            ),
        ],
      ),
    );
  }
}
