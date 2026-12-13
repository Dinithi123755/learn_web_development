const express = require('express');
const https = require('node:https');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { createHash } = require('node:crypto');

const app = express();
// Use a smaller TLS handshake for Firebase on mobile hotspot connections.
const firebaseAgent = new https.Agent({ keepAlive: true, ecdhCurve: 'X25519:P-256' });
const port = Number(process.env.PORT ?? 3000);
const databaseUrl = (process.env.FIREBASE_DATABASE_URL
  ?? 'https://web-development-app-3dc38-default-rtdb.asia-southeast1.firebasedatabase.app').replace(/\/+$/, '');
const topics = new Set(
  JSON.parse(readFileSync(join(__dirname, '../assets/course.json'), 'utf8')).map(({ id }) => id),
);
const segmenter = new Intl.Segmenter();
const noteFields = ['topicId', 'title', 'body'];
const notesPath = '/users/:uid/notes';
const notePath = `${notesPath}/:id`;

class ApiError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function endpoint(work) {
  return (request, response, next) => Promise.resolve(work(request, response)).catch(next);
}

function currentUser(request) {
  const uid = request.params.uid;
  const token = (request.get('Authorization') ?? '').match(/^Bearer\s+([^\s]+)$/i)?.[1];
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(uid) || !token) {
    throw new ApiError(401, 'Sign in to access these notes.');
  }
  return { uid, token };
}

function positiveId(value) {
  if (!Number.isSafeInteger(value) || value < 1 || value > 2 ** 52) {
    throw new ApiError(400, 'Use a positive integer note ID.');
  }
  return value;
}

function validateNote(body, id) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new ApiError(400, 'Send a JSON object with the note fields.');
  }
  const expected = id == null ? [...noteFields, 'id'] : noteFields;
  const keys = Object.keys(body);
  if (keys.length !== expected.length || keys.some((key) => !expected.includes(key))) {
    throw new ApiError(400, 'Use topicId, title, body and a numeric id when creating a note.');
  }
  if (id == null) id = positiveId(body.id);
  if (typeof body.topicId !== 'string' || !topics.has(body.topicId)) {
    throw new ApiError(400, 'Choose a valid course topic.');
  }
  const note = { id, topicId: body.topicId };
  for (const [field, limit] of [['title', 90], ['body', 3000]]) {
    if (typeof body[field] !== 'string') throw new ApiError(400, `Enter a note ${field}.`);
    note[field] = body[field].trim();
    if (!note[field] || Array.from(segmenter.segment(note[field])).length > limit) {
      throw new ApiError(400, `The note ${field} must be between 1 and ${limit} characters.`);
    }
  }
  return note;
}

async function firebaseRequest(uid, id, token, method = 'GET', data, etag) {
  const path = `/users/${encodeURIComponent(uid)}/notes${id == null ? '' : `/${id}`}.json`;
  const url = new URL(path, `${databaseUrl}/`);
  // Pass the user's token to Firebase to check access.
  url.searchParams.set('auth', token);
  const headers = { Accept: 'application/json' };
  // Use the ETag to avoid overwriting a newer edit.
  if (method === 'GET') headers['X-Firebase-ETag'] = 'true';
  if (etag) headers['If-Match'] = etag;
  const body = data === undefined ? undefined : JSON.stringify(data);
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json; charset=utf-8';
    headers['Content-Length'] = Buffer.byteLength(body);
  }
  let response;
  try {
    response = await requestFirebase(url, method, headers, body);
  } catch (_) {
    throw new ApiError(502, 'Could not reach Firebase. Check the laptop internet connection.');
  }
  const { text } = response;
  let value = null;
  if (text && text !== 'null') {
    try { value = JSON.parse(text); } catch (_) {
      throw new ApiError(502, 'Firebase returned an invalid response.');
    }
  }
  return { status: response.status, value, etag: response.etag };
}

function requestFirebase(url, method, headers, body) {
  return new Promise((resolve, reject) => {
    const request = https.request(url, {
      method,
      headers,
      agent: firebaseAgent,
      signal: AbortSignal.timeout(6500),
    }, (response) => {
      let text = '';
      response.setEncoding('utf8');
      response.on('data', (chunk) => { text += chunk; });
      response.on('error', reject);
      response.on('end', () => {
        resolve({ status: response.statusCode, etag: response.headers.etag, text });
      });
    });
    request.on('error', reject);
    request.end(body);
  });
}

function checkFirebase(result) {
  if (result.status === 401 || result.status === 403) {
    throw new ApiError(403, 'Firebase denied access. Check your sign-in and database rules.');
  }
  if (result.status >= 500) throw new ApiError(502, 'Firebase could not complete the request.');
  if (result.status !== 200) throw new ApiError(502, `Firebase returned HTTP ${result.status}.`);
}

function operationKey(request) {
  const key = request.get('Idempotency-Key');
  if (!key || !/^[0-9a-f]{32}$/.test(key)) {
    throw new ApiError(400, 'A valid Idempotency-Key is required.');
  }
  return key;
}

function expectedVersionHeader(request) {
  const version = request.get('If-Match');
  if (!/^"[1-9][0-9]*"$/.test(version ?? '')) {
    throw new ApiError(400, 'Include the note version in If-Match.');
  }
  return version;
}

function etagFor(snapshot) {
  if (!snapshot.etag) throw new ApiError(502, 'Firebase did not provide a record version.');
  return snapshot.etag;
}

function sendNote(response, status, note) {
  if (status === 201) response.location(`/notes/${note.id}`);
  return response.status(status).json(note);
}

app.use(express.json({ limit: '48kb' }));
app.get('/health', (_request, response) => response.json({ status: 'ok', service: 'Firebase Notes REST API' }));
app.use(notesPath, (_request, response, next) => {
  response.set('Cache-Control', 'no-store');
  next();
});

app.get(notesPath, endpoint(async (request, response) => {
  const { uid, token } = currentUser(request);
  const result = await firebaseRequest(uid, null, token);
  checkFirebase(result);
  return response.json(result.value ?? {});
}));

app.get(notePath, endpoint(async (request, response) => {
  const { uid, token } = currentUser(request);
  const result = await firebaseRequest(uid, positiveId(Number(request.params.id)), token);
  checkFirebase(result);
  if (result.value == null) throw new ApiError(404, 'This note no longer exists.');
  return response.json(result.value);
}));

app.post(notesPath, endpoint(async (request, response) => {
  const { uid, token } = currentUser(request);
  const key = operationKey(request);
  const note = validateNote(request.body);
  for (let attempt = 0; attempt < 3; attempt++) {
    const current = await firebaseRequest(uid, note.id, token);
    checkFirebase(current);
    if (current.value?.lastOperation === key) return sendNote(response, 201, current.value);
    if (current.value != null) throw new ApiError(409, 'A note with this ID already exists.');
    const saved = { ...note, version: 1, lastOperation: key };
    const result = await firebaseRequest(uid, note.id, token, 'PUT', saved, etagFor(current));
    if (result.status === 412) continue;
    checkFirebase(result);
    return sendNote(response, 201, saved);
  }
  throw new ApiError(412, 'The note changed while it was being saved. Try again.');
}));

app.patch(notePath, endpoint(async (request, response) => {
  const { uid, token } = currentUser(request);
  const id = positiveId(Number(request.params.id));
  const key = operationKey(request);
  const expected = expectedVersionHeader(request);
  for (let attempt = 0; attempt < 3; attempt++) {
    const current = await firebaseRequest(uid, id, token);
    checkFirebase(current);
    if (current.value == null) throw new ApiError(404, 'This note no longer exists.');
    // The edit may have worked even if the app missed the reply.
    if (current.value.lastOperation === key) return sendNote(response, 200, current.value);
    if (expected !== `"${current.value.version}"`) {
      throw new ApiError(412, 'This note changed on the server. Refresh and try again.');
    }
    const fields = validateNote(request.body, id);
    const saved = { ...fields, version: current.value.version + 1, lastOperation: key };
    const result = await firebaseRequest(uid, id, token, 'PUT', saved, etagFor(current));
    if (result.status === 412) continue;
    checkFirebase(result);
    return sendNote(response, 200, saved);
  }
  throw new ApiError(412, 'The note changed while it was being updated. Refresh and try again.');
}));

app.delete(notePath, endpoint(async (request, response) => {
  const { uid, token } = currentUser(request);
  const id = positiveId(Number(request.params.id));
  operationKey(request);
  const expected = expectedVersionHeader(request);
  for (let attempt = 0; attempt < 3; attempt++) {
    const current = await firebaseRequest(uid, id, token);
    checkFirebase(current);
    // A retry can find the note already deleted.
    if (current.value == null) return response.status(204).end();
    if (expected !== `"${current.value.version}"`) {
      throw new ApiError(412, 'This note changed on the server. Refresh and try again.');
    }
    const result = await firebaseRequest(uid, id, token, 'DELETE', undefined, etagFor(current));
    if (result.status === 412) continue;
    if (result.status === 200) return response.status(204).end();
    checkFirebase(result);
  }
  throw new ApiError(412, 'The note changed while it was being deleted. Try again.');
}));

app.use((error, _request, response, _next) => {
  if (error instanceof ApiError) return response.status(error.status).json({ error: error.message });
  if (error.type === 'entity.parse.failed') {
    return response.status(400).json({ error: 'The request body contains invalid JSON.' });
  }
  if (error.type === 'entity.too.large') {
    return response.status(413).json({ error: 'The note is too large.' });
  }
  console.error('Notes API request failed.');
  return response.status(500).json({ error: 'Could not complete the notes request.' });
});

let pfx;
try {
  pfx = readFileSync(join(__dirname, 'certs/server.pfx'));
  if (!process.env.NOTES_API_PFX_PASSWORD) throw new Error('Missing password.');
} catch (_) {
  console.error('HTTPS certificate not found. Run PowerShell: .\\setup-tls.ps1');
  process.exit(1);
}

const server = https.createServer({ pfx, passphrase: process.env.NOTES_API_PFX_PASSWORD }, app);
server.listen(port, '0.0.0.0', () => {
  const publicCert = readFileSync(join(__dirname, '../assets/notes_api_certificate.pem'), 'utf8');
  const certificateDer = Buffer.from(
    publicCert.replace(/-----BEGIN CERTIFICATE-----|-----END CERTIFICATE-----|\s/g, ''),
    'base64',
  );
  const fingerprint = createHash('sha256').update(certificateDer).digest('hex');
  console.log(`Firebase Notes REST API listening securely on port ${server.address().port}.`);
  console.log(`Certificate pin: ${fingerprint}`);
  console.log('On a phone, set Profile > Notes API server IP to the laptop IPv4 address.');
});
server.on('error', (error) => {
  console.error(error.code === 'EADDRINUSE'
    ? `Port ${port} is already in use. Stop the existing server before starting another one.`
    : `Could not start the Notes API: ${error.message}`);
  process.exitCode = 1;
});
