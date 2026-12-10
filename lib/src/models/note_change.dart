import 'study_note.dart';

enum NoteOperation { create, update, delete }

class NoteChange {
  const NoteChange({
    required this.sequence,
    required this.key,
    required this.operation,
    required this.note,
    required this.expectedVersion,
  });

  final int sequence;
  final String key;
  final NoteOperation operation;
  final StudyNote note;
  final int? expectedVersion;

  factory NoteChange.fromRow(Map<String, Object?> row) => NoteChange(
    sequence: row['sequence']! as int,
    key: row['operation_key']! as String,
    operation: NoteOperation.values.byName(row['operation']! as String),
    note: StudyNote.fromRow(row),
    expectedVersion: row['expected_version'] as int?,
  );
}
