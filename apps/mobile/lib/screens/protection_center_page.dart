import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/process_scanner.dart';

class ProtectionCenterPage extends ConsumerStatefulWidget {
  const ProtectionCenterPage({super.key});

  @override
  ConsumerState<ProtectionCenterPage> createState() =>
      _ProtectionCenterPageState();
}

class _ProtectionCenterPageState extends ConsumerState<ProtectionCenterPage> {
  Map<String, dynamic>? _status;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await ref
          .read(apiProvider)
          .getMap('/api/v1/protection/status');
      if (mounted) setState(() => _status = status);
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = null;
          _error = friendlyApiError(error, ukrainian: ref.read(localeProvider));
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(ref.watch(localeProvider));
    final scanner = ref.watch(processScannerProvider);
    final modules = _status?['modules'];
    final email = _status?['email'];

    return PageScaffold(
      title: strings.protectionCenter,
      subtitle: strings.protectionSubtitle,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SurfaceCard(
                accent: GuardianColors.cyan,
                child: Row(
                  children: [
                    const Icon(
                      Icons.shield_outlined,
                      color: GuardianColors.cyan,
                    ),
                    const SizedBox(width: GuardianSpace.md),
                    Expanded(
                      child: Text(
                        _status?['overall_status']?.toString() ??
                            (_loading
                                ? strings.loading
                                : strings.apiUnavailable),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (!_loading)
                      IconButton(
                        tooltip: strings.retry,
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                  ],
                ),
              ),
              if (email is Map) ...[
                const SizedBox(height: GuardianSpace.md),
                SurfaceCard(
                  accent: GuardianColors.warning,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.mark_email_unread_outlined,
                        color: GuardianColors.warning,
                      ),
                      const SizedBox(width: GuardianSpace.md),
                      Expanded(child: Text(strings.automaticMailboxScanning)),
                      StatusBadge(
                        label: strings.notImplemented,
                        color: GuardianColors.warning,
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: GuardianSpace.md),
                SurfaceCard(
                  accent: GuardianColors.danger,
                  child: Row(
                    children: [
                      Expanded(child: Text(_error!)),
                      IconButton(
                        tooltip: strings.retry,
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ),
              ],
              if (_loading && modules == null) ...[
                const SizedBox(height: GuardianSpace.md),
                const LinearProgressIndicator(),
              ] else if (modules is List) ...[
                const SizedBox(height: GuardianSpace.md),
                for (final module in modules.whereType<Map>())
                  Padding(
                    padding: const EdgeInsets.only(bottom: GuardianSpace.md),
                    child: _ModuleCard(
                      module: module,
                      processSupported: scanner.isSupported,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({required this.module, required this.processSupported});

  final Map module;
  final bool processSupported;

  @override
  Widget build(BuildContext context) {
    final name = module['name']?.toString() ?? 'Security module';
    final serverState = module['state']?.toString() ?? 'Unknown';
    final state = name == 'Windows Process Review'
        ? processSupported
              ? 'Active'
              : 'Unsupported'
        : serverState;
    final color = switch (state.toLowerCase()) {
      'active' => GuardianColors.success,
      'not implemented' ||
      'not configured' ||
      'degraded' ||
      'inactive' => GuardianColors.warning,
      'unsupported' || 'error' => GuardianColors.danger,
      _ => GuardianColors.muted,
    };

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              StatusBadge(label: state, color: color),
            ],
          ),
          const SizedBox(height: GuardianSpace.md),
          Text(module['checks']?.toString() ?? ''),
          if (module['status_detail'] is String) ...[
            const SizedBox(height: GuardianSpace.xs),
            Text(
              module['status_detail'].toString(),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: color),
            ),
          ],
          if (module['threats'] is String) ...[
            const SizedBox(height: GuardianSpace.xs),
            Text(
              module['threats'].toString(),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (module['disclosure'] is String) ...[
            const SizedBox(height: GuardianSpace.xs),
            Text(
              module['disclosure'].toString(),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
