import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../app/design_system.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/device_history.dart';
import '../services/scan_report.dart';
import 'dashboard_page.dart' show SourceSwitch;
import 'shared_widgets.dart';

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _search = TextEditingController();
  Timer? _searchDelay;
  bool _showFilters = false;

  String _kind = '';
  String _level = '';
  String _period = '';
  String _sort = 'newest';
  int _page = 1;

  // State of the server history; the device history is read directly.
  HistoryPageData? _serverPage;
  Object? _serverError;
  bool _loading = false;
  int _request = 0;

  bool get _onServer =>
      ref.read(serverProvider).isConfigured && ref.read(serverHistoryProvider);

  HistoryQuery get _query => HistoryQuery(
    page: _page,
    kind: ScanKind.values.asNameMap()[_kind],
    level: RiskLevel.values.asNameMap()[_level],
    period: _period.isEmpty ? null : _period,
    sort: _sort,
    search: _search.text.trim(),
  );

  @override
  void initState() {
    super.initState();
    if (_onServer) _load();
  }

  @override
  void dispose() {
    _searchDelay?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_onServer) return;
    // Only the answer to the latest request may change the list.
    final request = ++_request;
    setState(() {
      _loading = true;
      _serverError = null;
    });
    HistoryPageData? page;
    Object? problem;
    try {
      final address = Uri(
        path: '/api/v1/history',
        queryParameters: _query.toParameters(),
      );
      page = HistoryPageData.fromServer(
        await ref.read(apiProvider).getMap(address.toString()),
      );
    } on DioException catch (error) {
      problem = error;
    } on FormatException catch (error) {
      problem = error;
    }
    if (!mounted || request != _request) return;
    // The last entry of the last page was deleted: go one page back.
    if (page != null && page.items.isEmpty && _page > 1) {
      _page--;
      return _load();
    }
    setState(() {
      _loading = false;
      _serverPage = page ?? _serverPage;
      _serverError = problem;
    });
  }

  void _change(VoidCallback update) {
    setState(() {
      update();
      _page = 1;
    });
    _load();
  }

  void _onSearch(String _) {
    _searchDelay?.cancel();
    _searchDelay = Timer(
      Duration(milliseconds: _onServer ? 350 : 120),
      () => _change(() {}),
    );
  }

  void _resetFilters() {
    _searchDelay?.cancel();
    _search.clear();
    _change(() => _kind = _level = _period = '');
  }

  void _showError(Object error) => showNotice(
    context,
    friendlyApiError(error, ref.read(stringsProvider)),
    icon: Icons.error_outline_rounded,
  );

  Future<void> _delete(HistoryEntry entry) async {
    final strings = ref.read(stringsProvider);
    final onServer = _onServer;
    final confirmed = await confirmAction(
      context,
      title: strings.deleteScan,
      content: Text(strings.deleteScanConfirm(onServer: onServer)),
      confirmLabel: strings.delete,
      cancelLabel: strings.cancel,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed || !mounted) return;
    if (!onServer) {
      await ref.read(deviceHistoryProvider).remove(entry.id);
      return;
    }
    try {
      await ref.read(apiProvider).delete('/api/v1/history/${entry.id}');
    } on DioException catch (error) {
      if (mounted) _showError(error);
    }
    if (mounted) await _load();
  }

  Future<void> _deleteAll() async {
    final strings = ref.read(stringsProvider);
    final onServer = _onServer;
    var count = ref.read(deviceHistoryProvider).length;
    if (onServer) {
      try {
        // The list can be filtered or out of date, but everything is deleted.
        count = HistoryPageData.fromServer(
          await ref.read(apiProvider).getMap('/api/v1/history?limit=1'),
        ).total;
      } on Exception catch (error) {
        if (mounted) _showError(error);
        return;
      }
      if (!mounted) return;
    }
    final confirmed = await confirmAction(
      context,
      title: strings.clearHistory,
      content: Text(strings.clearHistoryConfirm(count, onServer: onServer)),
      confirmLabel: strings.clearHistory,
      cancelLabel: strings.cancel,
      icon: Icons.delete_sweep_outlined,
    );
    if (!confirmed || !mounted) return;
    if (!onServer) {
      await ref.read(deviceHistoryProvider).clear();
      return;
    }
    try {
      await ref.read(apiProvider).delete('/api/v1/history');
    } on DioException catch (error) {
      if (mounted) _showError(error);
    }
    if (mounted) _change(() {});
  }

  Future<void> _export() async {
    final strings = ref.read(stringsProvider);
    try {
      final csv = _onServer
          ? await ref
                .read(apiProvider)
                .getText('/api/v1/history/export?format=csv')
          : ref.read(deviceHistoryProvider).toCsv();
      final desktop =
          !kIsWeb &&
          (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
      if (!desktop) {
        if (mounted) await copyText(context, csv, strings.exportCopied);
        return;
      }
      final folder =
          await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceAll(':', '-');
      final file = File(
        '${folder.path}${Platform.pathSeparator}ai-guardian-$stamp.csv',
      );
      // The mark tells Excel that the text is UTF-8.
      await file.writeAsString('\uFEFF$csv', flush: true);
      if (mounted) {
        showNotice(
          context,
          strings.exported(file.path),
          icon: Icons.check_rounded,
        );
      }
    } on DioException catch (error) {
      if (mounted) _showError(error);
    } on FileSystemException {
      if (mounted) {
        showNotice(
          context,
          strings.exportFailed,
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final history = ref.watch(deviceHistoryProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    final onServer = ref.watch(serverHistoryProvider) && configured;
    ref.listen(serverHistoryProvider, (_, _) {
      _serverPage = null;
      _change(() {});
    });

    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        var page = onServer ? _serverPage : history.find(_query);
        if (!onServer && page!.items.isEmpty && _page > 1) {
          _page = 1;
          page = history.find(_query);
        }
        final total = page?.total ?? 0;
        return PageScaffold(
          title: strings.threatHistory,
          subtitle: strings.historySubtitle,
          actions: [
            if (total > 0) ...[
              IconButton(
                tooltip: strings.exportHistory,
                onPressed: _export,
                icon: const Icon(Icons.download_rounded),
              ),
              IconButton(
                tooltip: strings.clearHistory,
                onPressed: _deleteAll,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (configured) ...[
                SourceSwitch(strings: strings),
                const SizedBox(height: GuardianSpace.md),
              ],
              _filters(strings),
              const SizedBox(height: GuardianSpace.md),
              if (onServer && _serverError != null)
                NoticePanel(
                  icon: Icons.cloud_off_rounded,
                  color: context.palette.danger,
                  message: friendlyApiError(_serverError!, strings),
                  action: Wrap(
                    children: [
                      TextButton(onPressed: _load, child: Text(strings.retry)),
                      TextButton(
                        onPressed: () => ref
                            .read(serverHistoryProvider.notifier)
                            .useServer(false),
                        child: Text(strings.showDeviceHistory),
                      ),
                    ],
                  ),
                )
              else if (page == null)
                LoadingBlocks(label: strings.loading, count: 5)
              else
                _results(page, strings),
            ],
          ),
        );
      },
    );
  }

  Widget _filters(AppStrings strings) {
    Widget choice(
      String label,
      String value,
      Map<String, String> options,
      ValueChanged<String> onChanged,
    ) => DropdownButtonFormField<String>(
      key: ValueKey('$label-$value-${strings.uk}'),
      initialValue: value,
      isExpanded: true,
      borderRadius: BorderRadius.circular(GuardianRadius.small),
      dropdownColor: context.palette.surfaceHigh,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final MapEntry(:key, :value) in options.entries)
          DropdownMenuItem(
            value: key,
            child: Text(value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) => _change(() => onChanged(value!)),
    );

    final search = TextField(
      controller: _search,
      onChanged: _onSearch,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: strings.searchHistory,
        prefixIcon: const Icon(Icons.search_rounded),
      ),
    );
    final choices = [
      choice(strings.scanType, _kind, {
        '': strings.allTypes,
        for (final kind in ScanKind.values) kind.name: strings.kind(kind),
      }, (value) => _kind = value),
      choice(strings.severity, _level, {
        '': strings.allLevels,
        for (final level in RiskLevel.values.reversed)
          level.name: strings.level(level),
      }, (value) => _level = value),
      choice(strings.dateRange, _period, {
        '': strings.anyDate,
        'day': strings.lastDay,
        'week': strings.lastWeek,
        'month': strings.lastMonth,
      }, (value) => _period = value),
      choice(strings.sortBy, _sort, {
        'newest': strings.newestFirst,
        'oldest': strings.oldestFirst,
        'risk_high': strings.highestRiskFirst,
        'risk_low': strings.lowestRiskFirst,
      }, (value) => _sort = value),
    ];
    final active = [_kind, _level, _period].where((v) => v.isNotEmpty).length;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 700) {
          return Column(
            children: [
              search,
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final (index, item) in choices.indexed) ...[
                    if (index > 0) const SizedBox(width: 12),
                    Expanded(child: item),
                  ],
                ],
              ),
            ],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: GuardianSpace.sm),
                Badge(
                  isLabelVisible: active > 0,
                  label: Text('$active'),
                  backgroundColor: context.palette.primary,
                  textColor: Colors.white,
                  child: IconButton.outlined(
                    tooltip: strings.severity,
                    isSelected: _showFilters,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(54, 54),
                      side: BorderSide(color: context.palette.outline),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          GuardianRadius.small,
                        ),
                      ),
                    ),
                    onPressed: () =>
                        setState(() => _showFilters = !_showFilters),
                    icon: const Icon(Icons.tune_rounded),
                  ),
                ),
              ],
            ),
            AnimatedSize(
              duration: Motion.of(context, Motion.normal),
              curve: Motion.curve,
              alignment: Alignment.topCenter,
              child: _showFilters
                  ? Column(
                      children: [
                        for (final item in choices) ...[
                          const SizedBox(height: 14),
                          item,
                        ],
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );
  }

  Widget _results(HistoryPageData page, AppStrings strings) {
    if (page.items.isEmpty) {
      final filtered = _query.isFiltered;
      return SurfaceCard(
        child: EmptyState(
          icon: filtered
              ? Icons.filter_alt_off_outlined
              : Icons.history_rounded,
          title: filtered ? strings.noHistoryMatching : strings.noHistory,
          message: filtered
              ? strings.noHistoryMatchingText
              : strings.noHistoryText,
          action: filtered
              ? TextButton(
                  onPressed: _resetFilters,
                  child: Text(strings.resetFilters),
                )
              : null,
        ),
      );
    }
    final pages = (page.total / HistoryQuery.pageSize).ceil();
    return AnimatedOpacity(
      opacity: _loading ? 0.55 : 1,
      duration: Motion.of(context, Motion.fast),
      child: SurfaceCard(
        padding: const EdgeInsets.all(GuardianSpace.md),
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
                  onTap: () => showHistoryDetails(
                    context,
                    entry,
                    strings,
                    ref.read(securityEngineProvider),
                  ),
                  trailing: IconButton(
                    key: Key('delete-${entry.id}'),
                    tooltip: strings.deleteScan,
                    onPressed: () => _delete(entry),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  ),
                ),
              ),
            ],
            if (pages > 1) ...[
              const Divider(),
              const SizedBox(height: GuardianSpace.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: strings.previousPage,
                    onPressed: _page > 1 && !_loading
                        ? () => _goTo(_page - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  const SizedBox(width: GuardianSpace.sm),
                  Flexible(
                    child: Text(
                      strings.pageOf(_page, pages),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(width: GuardianSpace.sm),
                  IconButton(
                    tooltip: strings.nextPage,
                    onPressed: _page < pages && !_loading
                        ? () => _goTo(_page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _goTo(int page) {
    setState(() => _page = page);
    _load();
  }
}
