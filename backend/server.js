const express = require('express');
const { createHash } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { DatabaseSync } = require('node:sqlite');

const app = express();
const port = Number(process.env.PORT ?? 3000);
const database = new DatabaseSync(process.env.NOTES_DB ?? join(__dirname, 'notes.sqlite'));
const topics = new Set(
  JSON.parse(readFileSync(join(__dirname, '../assets/course.json'), 'utf8')).map(({ id }) => id),
);
const segmenter = new Intl.Segmenter();
const fields = ['topicId', 'title', 'body'];

database.exec('PRAGMA busy_timeout = 5000; PRAGMA journal_mode = WAL;');

function transaction(work) {
  database.exec('BEGIN IMMEDIATE');
  try {
    const result = work();
    database.exec('COMMIT');
    return result;
  } catch (error) {
    database.exec('ROLLBACK');
    throw error;
  }
}

transaction(() => {
  if (database.prepare('PRAGMA user_version').get().user_version !== 0) return;
  database.exec(`
    CREATE TABLE notes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      topic_id TEXT NOT NULL,
      title TEXT NOT NULL,
      body TEXT NOT NULL,
      version INTEGER NOT NULL DEFAULT 1
    );
    CREATE TABLE note_operations (
      operation_key TEXT PRIMARY KEY,
      fingerprint TEXT NOT NULL,
      status INTEGER NOT NULL,
      result TEXT
    );
  `);
  const seed = JSON.parse(readFileSync(join(__dirname, 'notes.json'), 'utf8'));
  const insert = database.prepare('INSERT INTO notes (id, topic_id, title, body) VALUES (?, ?, ?, ?)');
  for (const note of seed) insert.run(note.id, note.topicId, note.title, note.body);
  database.exec('PRAGMA user_version = 1');
});

const selectNote = 'SELECT id, topic_id AS topicId, title, body, version FROM notes';
const allNotes = database.prepare(`${selectNote} ORDER BY title COLLATE NOCASE, id`);
const findNote = database.prepare(`${selectNote} WHERE id = ?`);
const insertNote = database.prepare('INSERT INTO notes (id, topic_id, title, body) VALUES (?, ?, ?, ?)');
const updateNote = database.prepare('UPDATE notes SET topic_id = ?, title = ?, body = ?, version = version + 1 WHERE id = ?');
const removeNote = database.prepare('DELETE FROM notes WHERE id = ?');
const findOperation = database.prepare('SELECT fingerprint, status, result FROM note_operations WHERE operation_key = ?');
const saveOperation = database.prepare('INSERT INTO note_operations (operation_key, fingerprint, status, result) VALUES (?, ?, ?, ?)');

class ApiError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function positiveId(value) {
  if (!Number.isSafeInteger(value) || value < 1) {
    throw new ApiError(400, 'Use a positive integer note ID.');
  }
  return value;
}

function validatedNote(body, existing) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new ApiError(400, 'Send a JSON object with the note fields.');
  }
  const keys = Object.keys(body);
  const allowed = existing ? fields : [...fields, 'id'];
  if (keys.length === 0 || keys.some((key) => !allowed.includes(key))) {
    throw new ApiError(400, 'Use topicId, title and body for note data.');
  }
  const note = { ...existing, ...body };
  if (!topics.has(note.topicId)) throw new ApiError(400, 'Choose a topic from the course.');
  for (const [field, limit] of [['title', 90], ['body', 3000]]) {
    if (typeof note[field] !== 'string') {
      throw new ApiError(400, `Enter a note ${field}.`);
    }
    note[field] = note[field].trim();
    if (!note[field] || Array.from(segmenter.segment(note[field])).length > limit) {
      throw new ApiError(400, `The note ${field} must be between 1 and ${limit} characters.`);
    }
  }
  return note;
}

function existingNote(request) {
  const id = positiveId(Number(request.params.id));
  const note = findNote.get(id);
  if (!note) throw new ApiError(404, 'This note no longer exists.');
  const expected = request.get('If-Match');
  if (expected != null && expected !== `"${note.version}"`) {
    throw new ApiError(412, 'This note changed on the server.');
  }
  return note;
}

function writeNote(request, response, work) {
  const key = request.get('Idempotency-Key');
  if (key != null && !/^[a-zA-Z0-9_-]{1,80}$/.test(key)) {
    throw new ApiError(400, 'Invalid Idempotency-Key.');
  }
  const fingerprint = key && createHash('sha256').update(JSON.stringify([
    request.method, request.path, request.get('If-Match'), request.body,
  ])).digest('hex');
  const result = transaction(() => {
    const previous = key && findOperation.get(key);
    if (previous) {
      if (previous.fingerprint !== fingerprint) {
        throw new ApiError(409, 'That operation key was already used for a different change.');
      }
      return { status: previous.status, note: JSON.parse(previous.result) };
    }
    const fresh = work();
    if (key) saveOperation.run(key, fingerprint, fresh.status, JSON.stringify(fresh.note ?? null));
    return fresh;
  });
  if (result.note) {
    if (result.status === 201) response.location(`/notes/${result.note.id}`);
    return response.status(result.status).json(result.note);
  }
  return response.status(result.status).end();
}

app.use(express.json({ limit: '48kb' }));
app.use('/notes', (_request, response, next) => {
  response.set('Cache-Control', 'no-store');
  next();
});

app.get('/notes', (_request, response) => response.json(allNotes.all()));

app.get('/notes/:id', (request, response) => response.json(existingNote(request)));

app.post('/notes', (request, response) => writeNote(request, response, () => {
  const note = validatedNote(request.body);
  const id = note.id === undefined ? null : positiveId(note.id);
  if (id !== null && id > 2 ** 52) throw new ApiError(400, 'The supplied note ID is too large.');
  if (id !== null && findNote.get(id)) throw new ApiError(409, 'A note with this ID already exists.');
  const { lastInsertRowid } = insertNote.run(id, note.topicId, note.title, note.body);
  return { status: 201, note: findNote.get(lastInsertRowid) };
}));

app.patch('/notes/:id', (request, response) => writeNote(request, response, () => {
  const current = existingNote(request);
  const note = validatedNote(request.body, current);
  updateNote.run(note.topicId, note.title, note.body, current.id);
  return { status: 200, note: findNote.get(current.id) };
}));

app.delete('/notes/:id', (request, response) => writeNote(request, response, () => {
  removeNote.run(existingNote(request).id);
  return { status: 204 };
}));

app.use((error, _request, response, _next) => {
  if (error instanceof ApiError) return response.status(error.status).json({ error: error.message });
  if (error.type === 'entity.parse.failed') {
    return response.status(400).json({ error: 'The request body contains invalid JSON.' });
  }
  if (error.type === 'entity.too.large') {
    return response.status(413).json({ error: 'The note is too large.' });
  }
  console.error('Notes API request failed:', error.message);
  return response.status(500).json({ error: 'Could not complete the notes request.' });
});

const server = app.listen(port, '127.0.0.1', (error) => {
  if (error) {
    console.error(error.code === 'EADDRINUSE'
      ? `Port ${port} is already in use. Stop the existing server before starting another one.`
      : `Could not start the Notes API: ${error.message}`);
    database.close();
    process.exitCode = 1;
    return;
  }
  console.log(`Notes API listening at http://127.0.0.1:${server.address().port}/notes`);
});
