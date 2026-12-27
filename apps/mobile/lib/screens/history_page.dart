import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path_provider/path_provider.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/device_history.dart';
import '../services/scan_report.dart';
import 'dashboard_page.dart' show SourceSwitch;
import 'history_list.dart';
import 'shared_widgets.dart';

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _search = TextEditingController();
  Timer? _searchDelay;

  HistoryFilter _filter = const HistoryFilter();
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
    kind: ScanKind.values.asNameMap()[_filter.kind],
    level: RiskLevel.values.asNameMap()[_filter.level],
    period: _filter.period.isEmpty ? null : _filter.period,
    sort: _filter.sort,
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

  void _change([HistoryFilter? filter]) {
    setState(() {
      _filter = filter ?? _filter;
      _page = 1;
    });
    _load();
  }

  void _onSearch(String _) {
    _searchDelay?.cancel();
    _searchDelay = Timer(
      Duration(milliseconds: _onServer ? 350 : 120),
      _change,
    );
  }

  void _resetFilters() {
    _searchDelay?.cancel();
    _search.clear();
    _change(HistoryFilter(sort: _filter.sort));
  }

  void _goTo(int page) {
    setState(() => _page = page);
    _load();
  }

  void _showError(Object error) => showNotice(
    context,
    friendlyApiError(error, ref.read(stringsProvider)),
    icon: AppIcons.circleAlert,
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
      icon: AppIcons.trash2,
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
      icon: AppIcons.trash2,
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
    if (mounted) _change();
  }

  Future<void> _export() async {
    final strings = ref.read(stringsProvider);
    try {
      final csv = _onServer
          ? await ref
                .read(apiProvider)
                .getText('/api/v1/history/export?format=csv')
          : ref.read(deviceHistoryProvider).toCsv();
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        if (mounted) await copyText(context, csv, strings.exportCopied);
        return;
      }
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceAll(':', '-');
      final name = 'ai-guardian-$stamp.csv';
      // The mark tells Excel that the text is UTF-8.
      final text = '\uFEFF$csv';
      var place = name;
      if (kIsWeb) {
        // The browser saves it like any other download.
        await XFile.fromData(
          utf8.encode(text),
          mimeType: 'text/csv',
          name: name,
        ).saveTo(name);
      } else {
        final folder =
            await getDownloadsDirectory() ??
            await getApplicationDocumentsDirectory();
        place = '${folder.path}${Platform.pathSeparator}$name';
        await File(place).writeAsString(text, flush: true);
      }
      if (mounted) {
        showNotice(context, strings.exported(place), icon: AppIcons.check);
      }
    } on DioException catch (error) {
      if (mounted) _showError(error);
    } on FileSystemException {
      if (mounted) {
        showNotice(context, strings.exportFailed, icon: AppIcons.circleAlert);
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
      _change();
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
          scope: configured ? SourceSwitch(strings: strings) : null,
          actions: [
            if (total > 0) ...[
              AppIconButton(
                icon: AppIcons.download,
                tooltip: strings.exportHistory,
                onPressed: _export,
              ),
              AppIconButton(
                icon: AppIcons.trash2,
                tooltip: strings.clearHistory,
                onPressed: _deleteAll,
              ),
            ],
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Nothing to choose from before the first check.
              if (page == null || total > 0 || _query.isFiltered) ...[
                HistoryFilters(
                  search: _search,
                  filter: _filter,
                  strings: strings,
                  onSearch: _onSearch,
                  onChanged: _change,
                ),
                const SizedBox(height: GuardianSpace.lg),
              ],
              if (onServer && _serverError != null)
                NotificationCard(
                  icon: AppIcons.cloudOff,
                  tone: Tone.danger,
                  message: friendlyApiError(_serverError!, strings),
                  action: Wrap(
                    spacing: GuardianSpace.sm,
                    runSpacing: GuardianSpace.sm,
                    children: [
                      SecondaryButton(
                        icon: AppIcons.refreshCw,
                        label: strings.retry,
                        onPressed: _load,
                      ),
                      SecondaryButton(
                        icon: AppIcons.monitorSmartphone,
                        label: strings.showDeviceHistory,
                        onPressed: () => ref
                            .read(serverHistoryProvider.notifier)
                            .useServer(false),
                      ),
                    ],
                  ),
                )
              else if (page == null)
                LoadingState(label: strings.loading, count: 6, height: 48)
              else
                _results(page, strings),
            ],
          ),
        );
      },
    );
  }

  Widget _results(HistoryPageData page, AppStrings strings) {
    if (page.items.isEmpty) {
      final filtered = _query.isFiltered;
      return SecurityCard(
        child: EmptyState(
          icon: filtered ? AppIcons.funnelX : AppIcons.history,
          title: filtered ? strings.noHistoryMatching : strings.noHistory,
          message: filtered
              ? strings.noHistoryMatchingText
              : strings.noHistoryText,
          action: filtered
              ? SecondaryButton(
                  icon: AppIcons.rotateCcw,
                  label: strings.resetFilters,
                  onPressed: _resetFilters,
                )
              : PrimaryButton(
                  icon: AppIcons.scanSearch,
                  label: strings.scanUrlAction,
                  onPressed: () => context.go('/link'),
                ),
        ),
      );
    }
    return AnimatedOpacity(
      opacity: _loading ? 0.55 : 1,
      duration: Motion.of(context, Motion.fast),
      child: HistoryResults(
        page: page,
        number: _page,
        sort: _filter.sort,
        strings: strings,
        onSort: (sort) => _change(_filter.copyWith(sort: sort)),
        onPage: _loading ? null : _goTo,
        onOpen: (entry) => showHistoryDetails(
          context,
          entry,
          strings,
          ref.read(securityEngineProvider),
        ),
        onDelete: _delete,
      ),
    );
  }
}
