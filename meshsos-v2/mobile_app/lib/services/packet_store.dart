import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class PacketStore {
  Database? _database;

  Future<void> initialize() async {
    final directory = await getApplicationDocumentsDirectory();
    _database = await openDatabase(
      '${directory.path}${Platform.pathSeparator}meshsos_packets.db',
      version: 1,
      onCreate: (database, version) async {
        await database.execute('''
          CREATE TABLE packets (
            packet_id TEXT PRIMARY KEY,
            packet_json TEXT NOT NULL,
            score REAL NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');
        await database.execute(
          'CREATE INDEX packets_priority ON packets(score DESC, created_at ASC)',
        );
      },
    );
  }

  Future<bool> contains(String packetId) async {
    final database = await _db;
    final rows = await database.rawQuery(
      'SELECT 1 FROM packets WHERE packet_id = ? LIMIT 1',
      [packetId],
    );
    return rows.isNotEmpty;
  }

  Future<void> save(
    Map<String, dynamic> packet, {
    required double score,
  }) async {
    final payload = packet['payload'] as Map<String, dynamic>;
    final database = await _db;
    await database.insert(
      'packets',
      {
        'packet_id': payload['packet_id'],
        'packet_json': jsonEncode(packet),
        'score': score,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<Map<String, dynamic>>> all() async {
    final database = await _db;
    final rows = await database.query(
      'packets',
      orderBy: 'score DESC, created_at ASC',
    );
    return rows
        .map(
          (row) =>
              jsonDecode(row['packet_json']! as String) as Map<String, dynamic>,
        )
        .toList();
  }

  Future<Database> get _db async =>
      _database ?? (throw StateError('PacketStore has not been initialized.'));
}
