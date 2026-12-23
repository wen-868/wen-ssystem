import '../foundation/platform_ports.dart';
import 'sync_models.dart';

class OutboxStore {
  OutboxStore({
    required KeyValueStorePort storage,
    this.storageKey = 'zx.sync.outbox.v1',
  }) : _storage = storage;

  final KeyValueStorePort _storage;
  final String storageKey;

  Future<List<OutboxRecord>> loadAll() async {
    final raw = await _storage.read(storageKey);
    if (raw == null || raw.isEmpty) return <OutboxRecord>[];
    try {
      return OutboxRecord.decodeList(raw);
    } catch (_) {
      return <OutboxRecord>[];
    }
  }

  Future<void> _saveAll(List<OutboxRecord> records) async {
    await _storage.write(storageKey, OutboxRecord.encodeList(records));
  }

  Future<void> upsert(OutboxRecord record) async {
    final records = await loadAll();
    final idx = records.indexWhere((r) => r.recordId == record.recordId);
    if (idx >= 0) {
      records[idx] = record;
    } else {
      records.add(record);
    }
    await _saveAll(records);
  }

  Future<void> replaceAll(List<OutboxRecord> records) => _saveAll(records);

  Future<OutboxRecord?> findByIdempotencyKey(String idempotencyKey) async {
    final records = await loadAll();
    for (final r in records) {
      if (r.idempotencyKey == idempotencyKey) return r;
    }
    return null;
  }

  Future<OutboxRecord?> findByRecordId(String recordId) async {
    final records = await loadAll();
    for (final r in records) {
      if (r.recordId == recordId) return r;
    }
    return null;
  }

  Future<List<OutboxRecord>> pending() async {
    final records = await loadAll();
    return records
        .where((r) =>
            r.status == OutboxRecordStatus.pending ||
            r.status == OutboxRecordStatus.sending)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  Future<void> remove(String recordId) async {
    final records = await loadAll();
    records.removeWhere((r) => r.recordId == recordId);
    await _saveAll(records);
  }

  Future<void> clear() => _storage.delete(storageKey);
}
