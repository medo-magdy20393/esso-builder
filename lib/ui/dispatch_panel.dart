import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/dispatch/dispatch_service.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/domain/approved_targets.dart';
import 'package:esso_builder/l10n/generated/app_localizations.dart';
import 'package:esso_builder/ui/run_detail_screen.dart';

/// Dispatch panel for one approved target + its selected repo (T08).
/// Dispatch is enabled only when the repo's default branch equals the
/// target's approved ref; the publish toggle exists only for targets that
/// support release publishing. Every dispatch asks for confirmation first.
class DispatchPanel extends ConsumerStatefulWidget {
  final ApprovedTarget target;
  final GitHubRepo repo;

  const DispatchPanel({super.key, required this.target, required this.repo});

  @override
  ConsumerState<DispatchPanel> createState() => _DispatchPanelState();
}

class _DispatchPanelState extends ConsumerState<DispatchPanel> {
  bool _publish = false;
  bool _busy = false;
  DispatchOutcome? _outcome;
  String? _errorKey;

  bool get _refMatches => widget.repo.defaultBranch == widget.target.approvedRef;

  Future<void> _confirmAndDispatch() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.dispatchConfirmTitle),
        content: Text(l10n.dispatchConfirmBody(
          widget.target.fullName,
          widget.target.workflowPath,
          widget.target.approvedRef,
          _publish ? l10n.publishOn : l10n.publishOff,
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.dispatch),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _dispatch();
  }

  Future<void> _dispatch() async {
    final service = ref.read(dispatchServiceProvider);
    if (service == null) return;
    setState(() {
      _busy = true;
      _errorKey = null;
      _outcome = null;
    });
    try {
      final outcome =
          await service.dispatch(target: widget.target, publishRelease: _publish);
      if (!mounted) return;
      setState(() => _outcome = outcome);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() => _errorKey = f.localizationKey);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reconcile() async {
    final service = ref.read(dispatchServiceProvider);
    final unknown = _outcome;
    if (service == null || unknown is! DispatchUnknown) return;
    setState(() => _busy = true);
    try {
      final runId = await service.reconcileOnce(unknown);
      if (!mounted) return;
      if (runId != null) setState(() => _outcome = DispatchKnown(runId));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final target = widget.target;
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(target.fullName,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('${target.workflowPath} @ ${target.approvedRef}'),
            if (!_refMatches)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l10n.dispatchRefMismatch,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.error)),
              ),
            if (target.supportsPublishRelease)
              SwitchListTile(
                title: Text(l10n.publishReleaseLabel),
                value: _publish,
                onChanged:
                    _busy ? null : (v) => setState(() => _publish = v),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: (_busy || !_refMatches) ? null : _confirmAndDispatch,
              child: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(l10n.dispatch),
            ),
            if (_errorKey != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_errorKey == 'errorForbiddenMissingActionsWrite'
                    ? l10n.errorForbiddenMissingActionsWrite
                    : l10n.errorGeneric),
              ),
            if (_outcome is DispatchKnown)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.dispatchStarted(
                        (_outcome as DispatchKnown).runId)),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RunDetailScreen(
                              target: widget.target,
                              runId: (_outcome as DispatchKnown).runId,
                            ),
                          ),
                        );
                      },
                      child: Text(l10n.viewRun),
                    ),
                  ],
                ),
              ),
            if (_outcome is DispatchUnknown)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.dispatchUnknown),
                    TextButton(
                      onPressed: _busy ? null : _reconcile,
                      child: Text(l10n.dispatchCheckNow),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
