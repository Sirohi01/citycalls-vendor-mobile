import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/job_repository.dart';

/// A job photo waiting for network.
class PendingPhoto {
  PendingPhoto({
    required this.id,
    required this.jobId,
    required this.category,
    required this.path,
    this.failure,
  });

  final String id;
  final String jobId;
  final String category; // BEFORE_SERVICE_IMAGE / AFTER_SERVICE_IMAGE
  final String path;
  final String? failure; // Set when the server refused it for good.

  Map<String, dynamic> toJson() => {
        'id': id,
        'jobId': jobId,
        'category': category,
        'path': path,
        if (failure != null) 'failure': failure,
      };

  factory PendingPhoto.fromJson(Map<String, dynamic> json) => PendingPhoto(
        id: json['id'] as String,
        jobId: json['jobId'] as String,
        category: json['category'] as String,
        path: json['path'] as String,
        failure: json['failure'] as String?,
      );
}

/// Offline queue for before/after work photos.
///
/// A photo taken with no signal is copied into the app's own storage (the
/// camera's temp file can be cleaned up by the OS) and listed in a small
/// JSON file. When the network returns it is uploaded and attached to the
/// job's visit with an images-only UPDATE_WORK — the API merges images, so a
/// photo arriving later never overwrites anything.
class PhotoQueue {
  PhotoQueue(this._repo);

  final JobRepository _repo;
  final pending = ValueNotifier<List<PendingPhoto>>(const []);
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  bool _loaded = false;
  bool _flushing = false;

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'pending_photos'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _indexFile() async => File(p.join((await _dir()).path, 'queue.json'));

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _indexFile();
      if (await file.exists()) {
        final list = jsonDecode(await file.readAsString()) as List;
        pending.value = list
            .whereType<Map<String, dynamic>>()
            .map(PendingPhoto.fromJson)
            .where((e) => File(e.path).existsSync())
            .toList();
      }
    } catch (_) {
      pending.value = const [];
    }
  }

  Future<void> _save() async {
    final file = await _indexFile();
    await file.writeAsString(
        jsonEncode(pending.value.map((e) => e.toJson()).toList()));
  }

  /// Starts flushing whenever connectivity comes back.
  void start() {
    unawaited(_load().then((_) => flush()));
    _connectivity ??= Connectivity().onConnectivityChanged.listen((links) {
      if (!links.contains(ConnectivityResult.none)) flush();
    });
  }

  void stop() {
    _connectivity?.cancel();
    _connectivity = null;
  }

  /// Keeps [files] for later upload to [jobId].
  Future<void> enqueue(String jobId, String category, List<File> files) async {
    await _load();
    final dir = await _dir();
    final added = <PendingPhoto>[];
    for (final f in files) {
      final id = const Uuid().v4();
      final ext = p.extension(f.path).isEmpty ? '.jpg' : p.extension(f.path);
      final copy = await f.copy(p.join(dir.path, '$id$ext'));
      added.add(PendingPhoto(
          id: id, jobId: jobId, category: category, path: copy.path));
    }
    pending.value = [...pending.value, ...added];
    await _save();
  }

  int countFor(String jobId) =>
      pending.value.where((e) => e.jobId == jobId && e.failure == null).length;

  /// Uploads what it can. Stops at the first network failure; a photo the
  /// server refuses for good is kept, marked failed, so it isn't retried
  /// forever but also isn't silently lost.
  Future<void> flush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      await _load();
      for (final item in List.of(pending.value)) {
        if (item.failure != null) continue;
        final file = File(item.path);
        if (!await file.exists()) {
          _remove(item.id);
          continue;
        }
        try {
          final url =
              await _repo.uploadJobImage(item.jobId, file, category: item.category);
          await _repo.updateWork(
            item.jobId,
            beforeImages: item.category == 'BEFORE_SERVICE_IMAGE' ? [url] : null,
            afterImages: item.category == 'AFTER_SERVICE_IMAGE' ? [url] : null,
          );
          _remove(item.id);
          await file.delete().catchError((Object _) => file);
        } on DioException catch (e) {
          final code = e.response?.statusCode;
          final permanent = code != null &&
              code >= 400 &&
              code < 500 &&
              code != 401 &&
              code != 408 &&
              code != 429;
          if (!permanent) break; // Offline / server down: try again later.
          final body = e.response?.data;
          _markFailed(
              item.id,
              body is Map && body['message'] is String
                  ? body['message'] as String
                  : 'Upload refused ($code)');
        } on SyncRejectedException catch (e) {
          _markFailed(item.id, e.message);
        } catch (_) {
          break;
        }
      }
      await _save();
    } finally {
      _flushing = false;
    }
  }

  void _remove(String id) =>
      pending.value = pending.value.where((e) => e.id != id).toList();

  void _markFailed(String id, String message) => pending.value = [
        for (final e in pending.value)
          e.id == id
              ? PendingPhoto(
                  id: e.id,
                  jobId: e.jobId,
                  category: e.category,
                  path: e.path,
                  failure: message)
              : e,
      ];

  /// Drops a failed photo the technician chose to discard.
  Future<void> discard(String id) async {
    final item = pending.value.where((e) => e.id == id).firstOrNull;
    _remove(id);
    await _save();
    if (item != null) {
      await File(item.path).delete().catchError((Object _) => File(item.path));
    }
  }
}

/// Whether [error] means "no network" rather than "the server said no".
bool isNetworkFailure(Object error) =>
    error is SocketException ||
    (error is DioException &&
        (error.type == DioExceptionType.connectionError ||
            error.type == DioExceptionType.connectionTimeout ||
            error.type == DioExceptionType.sendTimeout ||
            error.type == DioExceptionType.receiveTimeout ||
            (error.type == DioExceptionType.unknown &&
                error.error is SocketException)));
