import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';

import '../data/api_client.dart';
import 'sync_repository.dart';
import 'local_database.dart';

// Per docs/manish/09-vendor-app-functional-plan.md §2 — pushes queued
// pending_actions to POST /service-requests/{id}/sync-batch "in client-
// recorded order, per action; server processes each independently... returns
// per-action success/conflict; engine marks each local action SYNCED or
// CONFLICT accordingly, never silently drops a conflict." The sync-batch
// endpoint is scoped to one ServiceRequest, so this groups the queue by
// jobId before posting — confirmed against serviceVisits.routes.ts/.service.ts
// (processSyncBatch), not guessed.
class SyncEngine {
  final SyncRepository _repo;
  final ApiClient _client;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _syncing = false;
  final _jobSyncs = <({String jobId, int generation}), Future<bool>>{};
  static const _batchSize = 100;

  SyncEngine(this._repo, this._client);

  void startWatchingConnectivity() {
    _connectivitySub ??= Connectivity().onConnectivityChanged.listen((results) {
      if (!results.contains(ConnectivityResult.none)) {
        // Fire and forget — a reconnect is a good moment to try, but nothing
        // here blocks the UI thread that triggered it.
        syncAll();
      }
    });
  }

  void dispose() {
    _connectivitySub?.cancel();
    _connectivitySub = null;
  }

  // Attempts to flush every job that currently has queued actions. Safe to
  // call as often as you like — re-entrant calls are ignored (`_syncing`
  // guard) rather than racing two flushes of the same queue.
  Future<void> syncAll() async {
    if (_syncing) return;
    _syncing = true;
    final generation = _client.sessionGeneration;
    try {
      if (await _client.readAccessToken() == null ||
          generation != _client.sessionGeneration) {
        return;
      }
      final jobIds = await _repo.jobIdsWithPendingActions();
      for (final jobId in jobIds) {
        if (generation != _client.sessionGeneration) return;
        await syncJob(jobId);
      }
    } finally {
      _syncing = false;
    }
  }

  // Returns true if every currently-queued action for this job synced
  // cleanly (APPLIED/REPLAYED) — false if anything is still PENDING
  // (network failure) or ended REJECTED (a real business-rule conflict the
  // Sync Issues screen needs to surface, not retried automatically).
  Future<bool> syncJob(String jobId) {
    final key = (jobId: jobId, generation: _client.sessionGeneration);
    return _jobSyncs.putIfAbsent(
      key,
      () => _syncPending(jobId, key.generation)
          .whenComplete(() => _jobSyncs.remove(key)),
    );
  }

  Future<bool> _syncPending(String jobId, int generation) async {
    if (await _client.readAccessToken() == null) return false;
    var allOk = true;
    while (generation == _client.sessionGeneration) {
      final batch = await _repo.pendingForJob(jobId, limit: _batchSize);
      if (generation != _client.sessionGeneration) return false;
      if (batch.isEmpty) return allOk;
      final result = await _sendBatch(jobId, batch);
      if (result == null) return false;
      allOk = allOk && result;
    }
    return false;
  }

  // A null result leaves the remaining actions queued in their original order.
  Future<bool?> _sendBatch(String jobId, List<PendingAction> pending) async {
    final List<Map<String, dynamic>> actionsPayload = pending
        .map(
          (a) => {
            'idempotencyKey': a.idempotencyKey,
            'clientTimestamp': a.clientTimestamp.toIso8601String(),
            'actionType': a.actionType,
            'payload': jsonDecode(a.payloadJson),
          },
        )
        .toList();

    try {
      final res = await _client.dio.post(
        '/service-requests/$jobId/sync-batch',
        data: {'actions': actionsPayload},
      );
      final results = (res.data['data'] as List).cast<Map<String, dynamic>>();
      final byKey = {for (final r in results) r['idempotencyKey'] as String: r};

      if (pending.any((action) => !byKey.containsKey(action.idempotencyKey))) {
        return null;
      }
      var allOk = true;
      for (final action in pending) {
        final result = byKey[action.idempotencyKey]!; // Server didn't report on it — leave PENDING, retry next flush.
        final status = result['status'] as String?;
        if (status == 'APPLIED' || status == 'REPLAYED') {
          await _repo.markSynced(
            action.id,
            message: result['message'] as String?,
          );
        } else {
          // REJECTED — a genuine conflict (e.g. stale status transition),
          // not a connectivity problem. Surfaced on the Sync Issues screen,
          // never silently retried per the functional plan's "never silently
          // drop a conflict."
          await _repo.markRejected(
            action.id,
            (result['message'] as String?) ?? 'Rejected by server',
          );
          allOk = false;
        }
      }
      return allOk;
    } on DioException catch (e) {
      // The server answered but refused the whole batch (validation 400,
      // access 403 from the menu-access guard, 404 job not visible to this
      // technician…). Retrying the identical batch can never succeed, so
      // these become REJECTED with the server's message — otherwise they'd
      // sit as "waiting to sync" forever while the screen claims success.
      // 401 (session), 408/429 (timeout / rate limit) and 5xx stay PENDING.
      final code = e.response?.statusCode;
      final permanent =
          code != null &&
          code >= 400 &&
          code < 500 &&
          code != 401 &&
          code != 408 &&
          code != 429;
      if (!permanent) return null;
      final body = e.response?.data;
      final message = body is Map && body['message'] is String
          ? body['message'] as String
          : 'Rejected by server ($code)';
      for (final action in pending) {
        await _repo.markRejected(action.id, message);
      }
      return false;
    } catch (_) {
      // Network/server unreachable — leave everything PENDING for the next
      // connectivity-triggered or manual sync attempt.
      return null;
    }
  }
}
