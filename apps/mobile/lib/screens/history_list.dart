import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/device_history.dart';
import '../services/scan_report.dart';
import 'shared_widgets.dart';

/// What the person has chosen above the list. An empty text means "any".
class HistoryFilter {
  const HistoryFilter({
    this.kind = '',
    this.level = '',
    this.period = '',
    this.sort = 'newest',
  });

  final String kind;
  final String level;
  final String period;
  final String sort;

  int get active => [kind, level, period].where((v) => v.isNotEmpty).length;

  HistoryFilter copyWith({
    String? kind,
    String? level,
    String? period,
    String? sort,
  }) => HistoryFilter(
    kind: kind ?? this.kind,
    level: level ?? this.level,
    period: period ?? this.period,
    sort: sort ?? this.sort,
  );
}

/// The search and the four choices: in one row, or folded away on a phone.
class HistoryFilters extends StatefulWidget {
  const HistoryFilters({
    super.key,
    required this.search,
    required this.filter,
    required this.strings,
    required this.onSearch,
    required this.onChanged,
  });

  final TextEditingController search;
  final HistoryFilter filter;
  final AppStrings strings;
  final ValueChanged<String> onSearch;
  final ValueChanged<HistoryFilter> onChanged;

  @override
  State<HistoryFilters> createState() => _HistoryFiltersState();
}

class _HistoryFiltersState extends State<HistoryFilters> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final filter = widget.filter;

    final search = SearchField(
      controller: widget.search,
      hint: strings.searchHistory,
      clearLabel: strings.clearSearch,
      onChanged: widget.onSearch,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 640;
        Widget choice(
          String label,
          String value,
          Map<String, String> options,
          HistoryFilter Function(String value) change,
        ) => AppDropdown<String>(
          label: label,
          value: value,
          items: options,
          expanded: narrow,
          onChanged: (value) => widget.onChanged(change(value)),
        );
        final choices = [
          choice(strings.scanType, filter.kind, {
            '': strings.allTypes,
            for (final kind in ScanKind.values) kind.name: strings.kind(kind),
          }, (value) => filter.copyWith(kind: value)),
          choice(strings.severity, filter.level, {
            '': strings.allLevels,
            for (final level in RiskLevel.values.reversed)
              level.name: strings.level(level),
          }, (value) => filter.copyWith(level: value)),
          choice(
            strings.dateRange,
            filter.period,
            {
              '': strings.anyDate,
              'day': strings.lastDay,
              'week': strings.lastWeek,
              'month': strings.lastMonth,
            },
            (value) => filter.copyWith(period: value),
          ),
          choice(strings.sortBy, filter.sort, {
            'newest': strings.newestFirst,
            'oldest': strings.oldestFirst,
            'risk_high': strings.highestRiskFirst,
            'risk_low': strings.lowestRiskFirst,
          }, (value) => filter.copyWith(sort: value)),
        ];
        final line = Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: choices,
        );
        const gap = SizedBox(height: GuardianSpace.sm);
        if (constraints.maxWidth >= 1040) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: search),
              const SizedBox(width: GuardianSpace.sm),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth - 260,
                ),
                child: line,
              ),
            ],
          );
        }
        if (!narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [search, gap, line],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: GuardianSpace.sm),
                Badge(
                  isLabelVisible: filter.active > 0,
                  label: Text('${filter.active}'),
                  backgroundColor: context.palette.primary,
                  textColor: Colors.white,
                  child: AppIconButton(
                    icon: AppIcons.slidersHorizontal,
                    tooltip: strings.filters,
                    selected: _open,
                    onPressed: () => setState(() => _open = !_open),
                  ),
                ),
              ],
            ),
            SwitchReveal(
              child: _open
                  ? Column(
                      children: [
                        for (final item in choices) ...[gap, item],
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );
  }
}

/// One page of the history: a table, or tiles where it does not fit.
class HistoryResults extends StatelessWidget {
  const HistoryResults({
    super.key,
    required this.page,
    required this.number,
    required this.sort,
    required this.strings,
    required this.onSort,
    required this.onPage,
    required this.onOpen,
    required this.onDelete,
  });

  final HistoryPageData page;
  final int number;
  final String sort;
  final AppStrings strings;
  final ValueChanged<String> onSort;

  /// Null while another page is loading.
  final ValueChanged<int>? onPage;
  final ValueChanged<HistoryEntry> onOpen;
  final ValueChanged<HistoryEntry> onDelete;

  @override
  Widget build(BuildContext context) => SecurityCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 720
              ? Padding(
                  padding: const EdgeInsets.all(GuardianSpace.sm),
                  child: Column(
                    children: [
                      for (final (index, entry) in page.items.indexed) ...[
                        if (index > 0) const Divider(),
                        Reveal(
                          key: ValueKey(entry.id),
                          order: index,
                          child: HistoryTile(
                            entry: entry,
                            strings: strings,
                            onTap: () => onOpen(entry),
                            trailing: _deleteButton(entry),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              : _table(context),
        ),
        _Footer(
          total: page.total,
          number: number,
          strings: strings,
          onPage: onPage,
        ),
      ],
    ),
  );

  Widget _deleteButton(HistoryEntry entry) => AppIconButton(
    key: Key('delete-${entry.id}'),
    icon: AppIcons.trash2,
    tooltip: strings.deleteScan,
    quiet: true,
    onPressed: () => onDelete(entry),
  );

  Widget _table(BuildContext context) => AppDataTable<HistoryEntry>(
    rows: page.items,
    rowKey: (entry) => ValueKey(entry.id),
    onOpen: onOpen,
    openLabel: (entry) =>
        '${strings.targetLabel(entry.kind, entry.target)}, '
        '${strings.riskLabel(entry.category)}',
    columns: [
      AppColumn(
        label: strings.target,
        flex: 3,
        cell: (context, entry) => Row(
          children: [
            Icon(entry.kind.icon, size: 16, color: context.palette.faint),
            const SizedBox(width: GuardianSpace.md),
            Flexible(
              child: Text(
                strings.targetLabel(entry.kind, entry.target),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.titleSmall,
              ),
            ),
          ],
        ),
      ),
      AppColumn(
        label: strings.scanType,
        width: 110,
        minimumWidth: 860,
        cell: (context, entry) =>
            Text(strings.kind(entry.kind), style: context.text.bodySmall),
      ),
      AppColumn(
        label: strings.mainSign,
        flex: 3,
        minimumWidth: 1080,
        cell: (context, entry) => _MainSign(entry: entry, strings: strings),
      ),
      AppColumn(
        label: strings.severity,
        width: 176,
        sorted: switch (sort) {
          'risk_high' => AppSort.descending,
          'risk_low' => AppSort.ascending,
          _ => null,
        },
        onSort: () => onSort(sort == 'risk_high' ? 'risk_low' : 'risk_high'),
        cell: (context, entry) => RiskBadge(entry: entry, strings: strings),
      ),
      AppColumn(
        label: strings.checkedAt,
        width: 132,
        sorted: switch (sort) {
          'newest' => AppSort.descending,
          'oldest' => AppSort.ascending,
          _ => null,
        },
        onSort: () => onSort(sort == 'newest' ? 'oldest' : 'newest'),
        cell: (context, entry) => Text(
          strings.dateTime(entry.createdAt),
          style: context.text.bodySmall?.digits,
        ),
      ),
      AppColumn(
        label: '',
        width: 40,
        cell: (context, entry) => _deleteButton(entry),
      ),
    ],
  );
}

/// The first of the signs, in words.
class _MainSign extends ConsumerWidget {
  const _MainSign({required this.entry, required this.strings});

  final HistoryEntry entry;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Text(
    entry.findings.isEmpty
        ? '—'
        : describeFinding(
            entry.findings.first,
            ref.watch(securityEngineProvider),
            strings,
          ).title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: context.text.bodySmall,
  );
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.total,
    required this.number,
    required this.strings,
    required this.onPage,
  });

  final int total;
  final int number;
  final AppStrings strings;
  final ValueChanged<int>? onPage;

  @override
  Widget build(BuildContext context) {
    final pages = (total / HistoryQuery.pageSize).ceil();
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: GuardianSpace.lg,
        vertical: GuardianSpace.sm,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(strings.checks(total), style: context.text.labelSmall),
          if (pages > 1)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  icon: AppIcons.chevronLeft,
                  tooltip: strings.previousPage,
                  onPressed: number > 1 && onPage != null
                      ? () => onPage!(number - 1)
                      : null,
                ),
                const SizedBox(width: GuardianSpace.xs),
                Flexible(
                  child: Text(
                    strings.pageOf(number, pages),
                    style: context.text.labelMedium?.digits,
                  ),
                ),
                const SizedBox(width: GuardianSpace.xs),
                AppIconButton(
                  icon: AppIcons.chevronRight,
                  tooltip: strings.nextPage,
                  onPressed: number < pages && onPage != null
                      ? () => onPage!(number + 1)
                      : null,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
