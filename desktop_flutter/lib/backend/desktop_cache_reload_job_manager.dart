import 'dart:async';

class ReloadAccount {
  const ReloadAccount({
    required this.dbId,
    required this.accountName,
    required this.url,
    this.type = '',
    this.accountInfo = const {},
    this.cacheEnabled = true,
    this.canIgnoreDomain = false,
  });

  final String dbId;
  final String accountName;
  final String url;
  final String type;
  final Map<String, Object?> accountInfo;
  final bool cacheEnabled;
  final bool canIgnoreDomain;
}

class ReloadAccountResult {
  const ReloadAccountResult({
    required this.dbId,
    required this.accountName,
    required this.type,
    required this.accountInfo,
    required this.status,
    required this.channelCount,
    required this.fetchedChannelCount,
    required this.censoredCategories,
    required this.censoredChannels,
    required this.logs,
    required this.reasons,
  });

  final String dbId;
  final String accountName;
  final String type;
  final Map<String, Object?> accountInfo;
  final String status;
  final int channelCount;
  final int fetchedChannelCount;
  final int censoredCategories;
  final int censoredChannels;
  final List<String> logs;
  final List<String> reasons;
}

class ReloadPendingFailure {
  const ReloadPendingFailure({
    required this.accountDbId,
    required this.accountName,
    required this.reason,
    required this.canIgnoreDomain,
  });

  final String accountDbId;
  final String accountName;
  final String reason;
  final bool canIgnoreDomain;
}

class ReloadJobSnapshot {
  const ReloadJobSnapshot({
    required this.jobId,
    required this.status,
    required this.accounts,
    required this.failurePolicy,
    required this.stopRequested,
    required this.completed,
    required this.logs,
    required this.finishedAt,
    this.pendingFailure,
  });

  final String jobId;
  final String status;
  final List<ReloadAccountResult> accounts;
  final String failurePolicy;
  final bool stopRequested;
  final int completed;
  final List<String> logs;
  final String finishedAt;
  final ReloadPendingFailure? pendingFailure;
}

abstract interface class ReloadCacheService {
  Future<void> reloadCacheWithPhases(
    ReloadAccount account,
    FutureOr<void> Function(String message) log,
  );
}

/// Contract for the asynchronous local cache reload job state machine.
class DesktopCacheReloadJobManager {
  DesktopCacheReloadJobManager({
    required this.cacheService,
    int Function(String accountDbId)? channelCountForAccount,
    Map<String, Object?> Function(String accountDbId)? refreshAccountInfo,
  }) : channelCountForAccount = channelCountForAccount ?? _noCachedChannels,
       refreshAccountInfo = refreshAccountInfo ?? _keepAccountInfo;

  final ReloadCacheService cacheService;
  final int Function(String accountDbId) channelCountForAccount;
  final Map<String, Object?> Function(String accountDbId) refreshAccountInfo;
  final Map<String, _ReloadJob> _jobs = {};
  int _nextJobId = 1;

  ReloadJobSnapshot start(List<ReloadAccount> accounts, String failurePolicy) {
    if (accounts.isEmpty)
      throw ArgumentError('At least one account is required');
    if (accounts.length > 200)
      throw ArgumentError('Too many accounts selected');
    if (_jobs.values.any(
      (job) => job.status == 'running' || job.status == 'waiting_for_decision',
    )) {
      throw StateError('A cache reload is already running');
    }
    final policy = _normalizePolicy(failurePolicy);
    final id = 'cache-reload-${_nextJobId++}';
    final job = _ReloadJob(id, List.unmodifiable(accounts), policy);
    _jobs[id] = job;
    while (_jobs.length > 50) {
      final oldest = _jobs.entries.first;
      if (oldest.value.isActive) break;
      _jobs.remove(oldest.key);
    }
    unawaited(_run(job));
    return _snapshot(job);
  }

  Future<ReloadJobSnapshot> waitForStatus(
    String jobId,
    String targetStatus, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final job = _jobs[jobId];
    if (job == null) throw StateError('Cache reload job was not found');
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (job.status == targetStatus) return _snapshot(job);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    throw TimeoutException(
      'Timed out waiting for cache reload status $targetStatus; current=${job.status}',
    );
  }

  bool decide(String jobId, String decision) {
    final job = _jobs[jobId];
    final pending = job?.pendingDecision;
    if (pending == null || pending.isCompleted) return false;
    if (decision != 'carryOn' &&
        decision != 'markBad' &&
        decision != 'markBadIgnoreDomain' &&
        decision != 'stopAll') {
      throw ArgumentError('Unknown cache reload decision');
    }
    if (decision == 'markBadIgnoreDomain' &&
        job!.pendingFailure?.canIgnoreDomain != true) {
      throw ArgumentError('This account cannot ignore similar URL failures');
    }
    pending.complete(decision);
    return true;
  }

  ReloadJobSnapshot? get(String jobId) {
    final job = _jobs[jobId];
    return job == null ? null : _snapshot(job);
  }

  bool stop(String jobId) {
    final job = _jobs[jobId];
    if (job == null ||
        (job.status != 'queued' &&
            job.status != 'running' &&
            job.status != 'waiting_for_decision')) {
      return false;
    }
    job.stopRequested = true;
    job.pendingDecision?.complete('stopAll');
    return true;
  }

  Future<void> _run(_ReloadJob job) async {
    job.status = 'running';
    final ignoredDomains = <String>{};
    for (var index = 0; index < job.accounts.length; index++) {
      if (job.stopRequested) {
        for (var next = index; next < job.accountStatuses.length; next++) {
          job.accountStatuses[next] = 'skipped';
        }
        break;
      }
      final account = job.accounts[index];
      if (!account.cacheEnabled) {
        job.accountStatuses[index] = 'skipped';
        continue;
      }
      job.accountStatuses[index] = 'running';
      final domain = account.canIgnoreDomain
          ? _failureDomain(account.url)
          : null;
      if (domain != null && ignoredDomains.contains(domain)) {
        job.accountStatuses[index] = 'skipped';
        continue;
      }
      var globalFailure = false;
      job.pendingFailure = null;
      job.pendingDecision = null;
      try {
        await cacheService.reloadCacheWithPhases(account, (message) async {
          job.accountLog(index, message);
          _recordMessage(job, index, message);
          if (globalFailure || !_isGlobalFailure(message)) return;
          globalFailure = true;
          final canIgnore = domain != null;
          var decision = job.failurePolicy;
          if (job.failurePolicy == 'ask') {
            job.pendingFailure = ReloadPendingFailure(
              accountDbId: account.dbId,
              accountName: account.accountName,
              reason: message,
              canIgnoreDomain: canIgnore,
            );
            job.pendingDecision = Completer<String>();
            job.status = 'waiting_for_decision';
            try {
              decision = await job.pendingDecision!.future.timeout(
                const Duration(minutes: 30),
                onTimeout: () => 'markBad',
              );
            } finally {
              job.pendingFailure = null;
              job.pendingDecision = null;
              if (!job.stopRequested) job.status = 'running';
            }
          }
          if (decision == 'carryOn') return;
          if (decision == 'markBadIgnoreDomain' && canIgnore) {
            ignoredDomains.add(domain);
          }
          final stopped = decision == 'stopAll';
          if (stopped) job.stopRequested = true;
          throw _ReloadAccountSkipped(stopped: stopped);
        });
        _finishSuccessfulAccount(job, index, account);
      } on _ReloadAccountSkipped catch (skip) {
        _setRetainedChannelCount(job, index, account);
        job.accountStatuses[index] = skip.stopped
            ? 'stopped'
            : job.channelCounts[index] > 0
            ? 'yellow'
            : 'failed';
        if (!skip.stopped) job.accountReasons[index].add('Marked bad by user.');
        if (skip.stopped) {
          for (
            var next = index + 1;
            next < job.accountStatuses.length;
            next++
          ) {
            job.accountStatuses[next] = 'skipped';
          }
          break;
        }
      } catch (error) {
        _setRetainedChannelCount(job, index, account);
        job.accountStatuses[index] = job.channelCounts[index] > 0
            ? 'yellow'
            : 'failed';
        final message = error.toString().replaceAll(
          RegExp(r'://[^/@\s]+@'),
          '://[redacted]@',
        );
        job.accountReasons[index].add(message);
        job.accountLog(index, message);
      }
      job.status = 'running';
    }
    job.pendingFailure = null;
    job.pendingDecision = null;
    job.status = job.stopRequested ? 'stopped' : 'completed';
    job.finishedAt = DateTime.now().toUtc().toIso8601String();
  }

  static int _noCachedChannels(String _) => 0;

  static Map<String, Object?> _keepAccountInfo(String _) => const {};

  void _recordMessage(_ReloadJob job, int index, String message) {
    final trimmed = message.trim();
    final fetched = RegExp(
      r'(?:Found\s+Channels\s+|Collected\s+)(\d+)(?:\s+channels)?',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (fetched != null) {
      job.fetchedCounts[index] = int.tryParse(fetched.group(1)!) ?? 0;
    }
    final censored = RegExp(
      r'Censored\s+(Categories|Channels)\s+(\d+)',
      caseSensitive: false,
    ).firstMatch(message);
    if (censored != null) {
      final count = int.tryParse(censored.group(2)!) ?? 0;
      if (censored.group(1)!.toLowerCase() == 'categories') {
        job.censoredCategoryCounts[index] += count;
      } else {
        job.censoredChannelCounts[index] += count;
      }
    }
    if (RegExp(
      r'All\s+(categories|channels)\s+removed\s+by\s+active\s+censoring\.\s+Keeping\s+existing\s+cache\.',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      job.fullCensoringZeroResults[index] = true;
    }
    if (trimmed.startsWith('Reload failed:') ||
        trimmed.startsWith('Failed:') ||
        trimmed == 'Handshake failed.' ||
        trimmed.startsWith('Handshake failed for') ||
        trimmed.startsWith('Network error while loading categories') ||
        trimmed.startsWith('Failed to parse channels') ||
        trimmed.startsWith('Last-resort fetch failed for category')) {
      job.criticalFailures[index] = true;
      job.accountReasons[index].add(trimmed);
    }
  }

  void _setRetainedChannelCount(
    _ReloadJob job,
    int index,
    ReloadAccount account,
  ) {
    final existing = channelCountForAccount(account.dbId);
    job.channelCounts[index] = existing < 0 ? 0 : existing;
  }

  void _finishSuccessfulAccount(
    _ReloadJob job,
    int index,
    ReloadAccount account,
  ) {
    final existing = channelCountForAccount(account.dbId);
    final retained = existing < 0 ? 0 : existing;
    job.channelCounts[index] = job.fetchedCounts[index] > retained
        ? job.fetchedCounts[index]
        : retained;
    if (job.criticalFailures[index]) {
      job.accountStatuses[index] = retained > 0 ? 'yellow' : 'failed';
      return;
    }
    if (job.fetchedCounts[index] <= 0 && !job.fullCensoringZeroResults[index]) {
      job.accountStatuses[index] = retained > 0 ? 'yellow' : 'empty';
      job.accountLogs[index].add('No channels found.');
      job.accountReasons[index].add('No channels loaded.');
      return;
    }
    job.accountStatuses[index] = 'done';
  }

  ReloadJobSnapshot _snapshot(_ReloadJob job) => ReloadJobSnapshot(
    jobId: job.id,
    status: job.status,
    accounts: [
      for (var index = 0; index < job.accounts.length; index++)
        ReloadAccountResult(
          dbId: job.accounts[index].dbId,
          accountName: job.accounts[index].accountName,
          type: job.accounts[index].type,
          accountInfo: _accountInfoFor(job.accounts[index]),
          status: job.accountStatuses[index],
          channelCount: job.channelCounts[index],
          fetchedChannelCount: job.criticalFailures[index]
              ? 0
              : job.fetchedCounts[index],
          censoredCategories: job.censoredCategoryCounts[index],
          censoredChannels: job.censoredChannelCounts[index],
          logs: List.unmodifiable(job.accountLogs[index]),
          reasons: List.unmodifiable(job.accountReasons[index]),
        ),
    ],
    failurePolicy: job.failurePolicy,
    stopRequested: job.stopRequested,
    completed: job.accountStatuses
        .where((status) => status != 'queued' && status != 'running')
        .length,
    logs: List.unmodifiable(job.logs),
    finishedAt: job.finishedAt,
    pendingFailure: job.pendingFailure,
  );

  String _normalizePolicy(String value) => switch (value) {
    'ask' => 'ask',
    'carryOn' => 'carryOn',
    'markBad' => 'markBad',
    'markBadIgnoreDomain' => 'markBadIgnoreDomain',
    'stopAll' => 'stopAll',
    _ => throw ArgumentError('Unknown cache reload failure policy'),
  };

  bool _isGlobalFailure(String message) {
    final lower = message.trim().toLowerCase();
    return lower.startsWith('global xtreme channel lookup failed') ||
        lower.startsWith('global xtreme channel lookup returned no channels') ||
        lower.startsWith('global stalker get_all_channels failed') ||
        lower.startsWith('no channels returned by get_all_channels') ||
        lower.startsWith('global vod category list failed:') ||
        lower.startsWith('global series category list failed:');
  }

  String? _failureDomain(String value) {
    final uri = Uri.tryParse(value.trim());
    final host = uri?.host.trim().toLowerCase() ?? '';
    if (host.isNotEmpty) return host;
    final normalized = value.trim().toLowerCase();
    return normalized.isEmpty ? null : normalized;
  }

  Map<String, Object?> _accountInfoFor(ReloadAccount account) {
    final refreshed = refreshAccountInfo(account.dbId);
    return refreshed.isEmpty ? account.accountInfo : refreshed;
  }
}

class _ReloadAccountSkipped implements Exception {
  const _ReloadAccountSkipped({required this.stopped});

  final bool stopped;
}

class _ReloadJob {
  _ReloadJob(this.id, this.accounts, this.failurePolicy)
    : accountStatuses = List.filled(accounts.length, 'queued'),
      accountLogs = List.generate(accounts.length, (_) => <String>[]),
      accountReasons = List.generate(accounts.length, (_) => <String>[]),
      fetchedCounts = List.filled(accounts.length, 0),
      channelCounts = List.filled(accounts.length, 0),
      censoredCategoryCounts = List.filled(accounts.length, 0),
      censoredChannelCounts = List.filled(accounts.length, 0),
      criticalFailures = List.filled(accounts.length, false),
      fullCensoringZeroResults = List.filled(accounts.length, false);

  final String id;
  final List<ReloadAccount> accounts;
  final String failurePolicy;
  final List<String> accountStatuses;
  final List<List<String>> accountLogs;
  final List<List<String>> accountReasons;
  final List<int> fetchedCounts;
  final List<int> channelCounts;
  final List<int> censoredCategoryCounts;
  final List<int> censoredChannelCounts;
  final List<bool> criticalFailures;
  final List<bool> fullCensoringZeroResults;
  final List<String> logs = [];
  String status = 'queued';
  bool stopRequested = false;
  String finishedAt = '';
  ReloadPendingFailure? pendingFailure;
  Completer<String>? pendingDecision;

  bool get isActive =>
      status == 'queued' ||
      status == 'running' ||
      status == 'waiting_for_decision';

  void accountLog(int index, String message) {
    final safe = message.replaceAll(RegExp(r'://[^/@\s]+@'), '://[redacted]@');
    accountLogs[index].add(safe);
    if (accountLogs[index].length > 500) accountLogs[index].removeAt(0);
  }

  void log(String message) {
    logs.add('${DateTime.now().toUtc().toIso8601String()} $message');
    if (logs.length > 2000) logs.removeAt(0);
  }
}
