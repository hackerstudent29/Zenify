import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// Serialize file mutations independently of slow network operations.
/// A failed operation fails its caller but cannot poison later writes.
class SerialTasks {
  Future<void> _tail = Future<void>.value();
  Future<T> run<T>(Future<T> Function() work) {
    final task = _tail.then((_) => work());
    _tail = task.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return task;
  }
}

typedef ListenRow = Map<String, dynamic>;

/// Keep the existing JSONL format and v1 line offset. A byte cursor is valid
/// only in this process, after a complete snapshot was acknowledged.
class ListenJournal {
  ListenJournal(
    this.file, {
    required this.readOffset,
    required this.saveOffset,
  });
  final File file;
  final int Function() readOffset;
  final Future<bool> Function(int) saveOffset;
  final _writes = SerialTasks();
  final _sync = SerialTasks();
  int _bytes = 0, _rows = 0;
  bool _needsSeparator = true;

  Stream<String> _lines(int start, int end) => file
      .openRead(start, end)
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());

  Future<void> _checkpoint(int n) async {
    if (!await saveOffset(n)) throw StateError('Journal checkpoint failed');
  }

  Future<void> append(ListenRow row) {
    final line = jsonEncode(row);
    return _writes.run(() async {
      var prefix = '';
      // A killed write can leave a truncated final line. Never join a new
      // event to it, even after a failed append.
      if (_needsSeparator && await file.exists()) {
        final n = await file.length();
        if (n > 0 && (await file.openRead(n - 1).first).first != 10) {
          prefix = '\n';
          _bytes = _rows = 0;
        }
      }
      _needsSeparator = true;
      await file.writeAsString(
        '$prefix$line\n',
        mode: FileMode.append,
        flush: true,
      );
      _needsSeparator = false;
    });
  }

  Future<bool> hasFiveRows() => _writes.run(() async {
    if (!await file.exists()) return false;
    return await _lines(0, await file.length()).take(5).length >= 5;
  });

  Future<bool> drain(Future<bool> Function(List<ListenRow>) send) =>
      _sync.run(() async {
        final end = await _writes.run(() => file.length());
        var ack = readOffset();
        if (ack < 0) {
          await _checkpoint(0);
          ack = 0;
        }
        final resume = ack == _rows && _bytes <= end;
        final start = resume ? _bytes : 0;
        var count = resume ? ack : 0;
        final batch = <ListenRow>[];
        Future<bool> commit() async {
          if (batch.isNotEmpty && !await send(List.unmodifiable(batch)))
            return false;
          await _checkpoint(count);
          ack = count;
          batch.clear();
          return true;
        }

        if (start < end) {
          await for (final line in _lines(start, end)) {
            if (++count <= ack) continue;
            try {
              final item = jsonDecode(line);
              if (item is ListenRow) batch.add(item);
            } on FormatException {
              // Retain the original physical line offsets for corrupt records.
            }
            if (count - ack == 50 && !await commit()) return false;
          }
        }
        if (count < ack) {
          // A legacy compaction may have completed before its offset was saved.
          await _checkpoint(0);
          _bytes = _rows = 0;
          return false;
        }
        if (count > ack && !await commit()) return false;
        _bytes = end;
        _rows = count;
        return _writes.run(() async {
          if (await file.length() != end) return false;
          if (count >= 200) {
            final tail = ListQueue<String>(100);
            await for (final line in _lines(0, end)) {
              if (tail.length == 100) tail.removeFirst();
              tail.addLast(line);
            }
            // Lower the cursor first. A crash may replay acknowledged IDs,
            // but it cannot mark a future append as already uploaded.
            await _replace(tail, beforeRename: () => _checkpoint(tail.length));
          }
          return true;
        });
      });

  Future<void> _replace(
    Iterable<String> lines, {
    Future<void> Function()? beforeRename,
  }) async {
    final temp = File('${file.path}.next');
    await temp.writeAsString('${lines.join('\n')}\n', flush: true);
    if (beforeRename != null) await beforeRename();
    await temp.rename(file.path);
    _bytes = _rows = 0;
    _needsSeparator = false;
  }

  /// Stage restored events at the front. Keep the entire local suffix,
  /// including any appends completed while the HTTP response was pending.
  /// An explicit refresh may scan a large backlog but holds only remote IDs.
  Future<List<ListenRow>> restore(
    List<ListenRow> remote, {
    bool force = false,
  }) => _sync.run(
    () => _writes.run(() async {
      final length = await file.exists() ? await file.length() : 0;
      final incoming = <String, ListenRow>{
        for (final row in remote)
          if (row['eventId'] != null) row['eventId'].toString(): row,
      };
      var count = 0;
      if (length > 0) {
        await for (final line in _lines(0, length)) {
          count++;
          if (!force && count >= 5) return <ListenRow>[];
          try {
            final m = jsonDecode(line);
            if (m is Map) incoming.remove(m['eventId']?.toString());
          } on FormatException {
            // Leave a corrupt row untouched when merging remote identities.
          }
        }
      }
      final fresh = incoming.values.toList();
      if (fresh.isEmpty) return fresh;
      final offset = readOffset();
      final synced = offset < 0 || offset > count ? 0 : offset;
      final temp = File('${file.path}.next');
      final sink = temp.openWrite();
      try {
        for (final row in fresh) {
          sink.writeln(jsonEncode(row));
        }
        if (length > 0) await sink.addStream(file.openRead(0, length));
        await sink.flush();
      } finally {
        await sink.close();
      }
      // If the process dies after rename but before the new checkpoint,
      // the old count is conservative and can only cause a retry.
      if (offset != synced) await _checkpoint(synced);
      await temp.rename(file.path);
      _bytes = _rows = 0;
      _needsSeparator = true;
      await _checkpoint(synced + fresh.length);
      return fresh;
    }),
  );
}
