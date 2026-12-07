import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/design_system.dart';
import '../app/strings.dart';

String riskLabel(AppStrings strings, Object? value) {
  switch (value?.toString().toUpperCase()) {
    case 'SAFE':
    case 'LOW':
      return strings.riskSafe;
    case 'SUSPICIOUS':
    case 'MEDIUM':
      return strings.riskSuspicious;
    case 'DANGEROUS':
    case 'MALICIOUS':
    case 'HIGH':
    case 'CRITICAL':
      return strings.riskMalicious;
    case 'UNKNOWN':
      return strings.riskUnknown;
    default:
      return value?.toString().isNotEmpty == true
          ? value.toString()
          : strings.riskUnknown;
  }
}

String scanStatusLabel(AppStrings strings, Object? value) {
  switch (value?.toString().toUpperCase()) {
    case 'DANGEROUS':
      return strings.scanDangerous;
    case 'SUSPICIOUS':
      return strings.scanSuspicious;
    case 'SAFE':
      return strings.scanSafe;
    case 'UNKNOWN':
      return strings.scanUnknown;
    case 'SCAN FAILED':
    case 'SCAN_FAILED':
      return strings.scanFailed;
    default:
      return value?.toString() ?? strings.scanUnknown;
  }
}

Color riskColor(num? score, {String? status}) {
  switch (status?.toUpperCase()) {
    case 'DANGEROUS':
    case 'MALICIOUS':
    case 'HIGH':
    case 'CRITICAL':
      return GuardianColors.danger;
    case 'SUSPICIOUS':
    case 'MEDIUM':
      return GuardianColors.warning;
    case 'SAFE':
    case 'LOW':
      return GuardianColors.success;
    case 'UNKNOWN':
    case 'SCAN FAILED':
    case 'SCAN_FAILED':
      return GuardianColors.muted;
  }
  if (score == null) return GuardianColors.muted;
  if (score >= 40) return GuardianColors.danger;
  if (score >= 20) return GuardianColors.warning;
  return GuardianColors.success;
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map(
        (item) => {
          for (final entry in item.entries)
            if (entry.key is String) entry.key as String: entry.value,
        },
      )
      .toList(growable: false);
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return value.whereType<String>().toList(growable: false);
}

class ScanResultCard extends StatelessWidget {
  const ScanResultCard({
    super.key,
    required this.result,
    required this.strings,
    this.link,
    this.onAskAssistant,
  });

  final Map<String, dynamic> result;
  final AppStrings strings;
  final String? link;
  final VoidCallback? onAskAssistant;

  Uri? _webUri() {
    final uri = Uri.tryParse(link?.trim() ?? '');
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return null;
    }
    return uri;
  }

  Future<void> _openLink(BuildContext context) async {
    final uri = _webUri();
    if (uri == null) {
      _showMessage(context, strings.unsafeLink);
      return;
    }

    final score = result['risk_score'];
    if (score == null || score is! num || score >= 20) {
      final proceed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: GuardianColors.warning,
            size: 36,
          ),
          title: Text(strings.suspiciousLinkTitle),
          content: Text(
            score is num
                ? strings.suspiciousLinkPrompt
                : strings.uncertainLinkPrompt,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings.openLink),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      _showMessage(context, strings.couldNotOpenLink);
    }
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final rawScore = result['risk_score'];
    final score = rawScore is num ? rawScore : null;
    final status = result['status']?.toString();
    final color = riskColor(score, status: status);
    final indicators = _mapList(result['indicators']);
    final explanations = _stringList(result['explanations']);
    final actions = _stringList(result['recommended_actions']);
    final links = _mapList(result['links']);
    final attachments = _mapList(result['attachments']);
    final prediction = result['ml_prediction'];
    final predictionMap = prediction is Map
        ? {
            for (final entry in prediction.entries)
              if (entry.key is String) entry.key as String: entry.value,
          }
        : null;
    final webUri = _webUri();

    return SurfaceCard(
      accent: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(GuardianRadius.small),
                ),
                child: Icon(
                  status == 'Dangerous' || score != null && score >= 40
                      ? Icons.gpp_bad_outlined
                      : status == 'Suspicious' || score != null && score >= 20
                      ? Icons.warning_amber_rounded
                      : status == 'Safe'
                      ? Icons.search_rounded
                      : Icons.help_outline,
                  color: color,
                ),
              ),
              const SizedBox(width: GuardianSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status == null
                          ? riskLabel(strings, result['risk_category'])
                          : scanStatusLabel(strings, status),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      strings.scanResult,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (result['reputation_sources'] is Map)
                      Padding(
                        padding: const EdgeInsets.only(top: GuardianSpace.sm),
                        child: Text(
                          '${strings.reputationSources}: '
                          '${(result['reputation_sources'] as Map).entries.map((entry) => '${entry.key}: ${entry.value}').join(', ')}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    if (score != null)
                      Padding(
                        padding: const EdgeInsets.only(top: GuardianSpace.sm),
                        child: Text(
                          strings.riskScoreDisclosure,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    if (status != null)
                      Padding(
                        padding: const EdgeInsets.only(top: GuardianSpace.sm),
                        child: Text(
                          status == 'Safe'
                              ? strings.safeVerdictDisclosure
                              : strings.urlScannerCoverageDisclosure,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                score == null ? '—' : '${score.toInt()}/100',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: GuardianSpace.lg),
          if (score != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(GuardianRadius.pill),
              child: LinearProgressIndicator(
                value: (score / 100).clamp(0, 1).toDouble(),
                minHeight: 7,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.08),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          if (result['status'] is String ||
              result['checked_at'] is String ||
              result['methods'] is List) ...[
            const SizedBox(height: GuardianSpace.lg),
            Wrap(
              spacing: GuardianSpace.sm,
              runSpacing: GuardianSpace.sm,
              children: [
                if (status != null)
                  StatusBadge(
                    label: scanStatusLabel(strings, status),
                    color: color,
                  ),
              ],
            ),
            if (result['checked_at'] is String)
              Padding(
                padding: const EdgeInsets.only(top: GuardianSpace.sm),
                child: Text(
                  '${strings.checkedAt}: ${result['checked_at']}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (result['methods'] is List)
              Padding(
                padding: const EdgeInsets.only(top: GuardianSpace.sm),
                child: Text(
                  '${strings.methodsUsed}: ${(result['methods'] as List).join(', ')}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
          if (result['sender'] is String || result['subject'] is String) ...[
            const SizedBox(height: GuardianSpace.lg),
            if (result['sender'] is String &&
                (result['sender'] as String).isNotEmpty)
              _DetailLine(
                icon: Icons.person_outline_rounded,
                text: '${strings.sender}: ${result['sender']}',
              ),
            if (result['subject'] is String &&
                (result['subject'] as String).isNotEmpty)
              _DetailLine(
                icon: Icons.subject_rounded,
                text: '${strings.subject}: ${result['subject']}',
              ),
          ],
          if (links.isNotEmpty) ...[
            const SizedBox(height: GuardianSpace.lg),
            SectionHeading(strings.detectedLinks),
            const SizedBox(height: GuardianSpace.sm),
            for (final item in links)
              _DetailLine(
                icon: Icons.link_rounded,
                text:
                    '${item['url'] ?? ''} · ${item['status'] ?? strings.riskUnknown}'
                    '${item['risk_score'] is num ? ' · risk ${item['risk_score']}' : ''}',
              ),
          ],
          if (attachments.isNotEmpty) ...[
            const SizedBox(height: GuardianSpace.lg),
            SectionHeading(strings.attachments),
            const SizedBox(height: GuardianSpace.sm),
            for (final item in attachments)
              _DetailLine(
                icon: Icons.attach_file_rounded,
                text:
                    '${item['name'] ?? ''} · ${item['risk'] ?? strings.riskUnknown}'
                    '${item['executed'] == false ? ' · not opened' : ''}',
              ),
          ],
          if (indicators.isNotEmpty) ...[
            const SizedBox(height: GuardianSpace.xl),
            SectionHeading(strings.indicatorTitle),
            const SizedBox(height: GuardianSpace.sm),
            for (final indicator in indicators)
              _DetailLine(
                icon: Icons.flag_outlined,
                text:
                    indicator['title']?.toString() ??
                    indicator['description']?.toString() ??
                    strings.riskUnknown,
              ),
          ],
          if (explanations.isNotEmpty) ...[
            const SizedBox(height: GuardianSpace.lg),
            SectionHeading(strings.explanations),
            const SizedBox(height: GuardianSpace.sm),
            for (final explanation in explanations)
              _DetailLine(icon: Icons.info_outline, text: explanation),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: GuardianSpace.lg),
            SectionHeading(strings.recommendedActions),
            const SizedBox(height: GuardianSpace.sm),
            for (final action in actions)
              _DetailLine(
                icon: Icons.arrow_forward_rounded,
                text: action,
                tint: GuardianColors.cyan,
              ),
          ],
          if (predictionMap != null) ...[
            const SizedBox(height: GuardianSpace.lg),
            SectionHeading(strings.modelPrediction),
            const SizedBox(height: GuardianSpace.sm),
            Text(
              '${strings.modelClassification}: ${predictionMap['prediction'] ?? '—'}',
            ),
            if (predictionMap['model_score'] is num)
              Text(
                '${strings.modelScore}: ${predictionMap['model_score']}/100',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: GuardianSpace.xs),
            Text(
              strings.modelScoreDisclosure,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (onAskAssistant != null) ...[
            const SizedBox(height: GuardianSpace.md),
            OutlinedButton.icon(
              onPressed: onAskAssistant,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(strings.askAssistantAboutScan),
            ),
          ],
          if (webUri != null) ...[
            const SizedBox(height: GuardianSpace.xl),
            FilledButton.icon(
              onPressed: () => _openLink(context),
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(
                score == null || score >= 20
                    ? strings.reviewAndOpen
                    : strings.openLink,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.icon, required this.text, this.tint});

  final IconData icon;
  final String text;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: GuardianSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(
            icon,
            size: 16,
            color: tint ?? Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: GuardianSpace.sm),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
