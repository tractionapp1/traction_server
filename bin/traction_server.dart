import 'dart:io';
import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';

import 'package:dotenv/dotenv.dart';
import 'package:traction_server/storage.dart';
import 'package:traction_server/azure_tts.dart';

final env = DotEnv()..load();

void main() async {
  print('Loaded Azure region: ${env['AZURE_REGION']}');

  final phraseDir = getPhraseStorageDir();
  print('Phrase storage directory: ${phraseDir.path}');

  final app = Router();

  // Single phrase generation
  app.get('/phrase', _handlePhrase);

  // Batch generation (Flutter uses this)
  app.post('/batch', _handleBatch);

  // Serve WAV files
  app.get('/audio/<filename>', _handleAudio);

  // Supported voices
  app.get('/voices', _handleVoices);

  // Clear cache
  app.post('/clear_cache', _handleClearCache);

  // Root
  app.get('/', (Request req) {
    return Response.ok('Traction server is running');
  });

  final handler = Pipeline()
      .addMiddleware(logRequests())
      .addHandler(app);

  final server = await io.serve(handler, InternetAddress.anyIPv4, 8080);
  print('Server running on http://${server.address.host}:${server.port}');
}

//
// Convert key → readable text
//
String _sanitizeText(String input) {
  return input
      .replaceAll('_', ' ')
      .replaceAll('-', ' ')
      .replaceAllMapped(RegExp(r'(\d)'), (m) => ' ${m[1]}')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

//
// Build public URL for WAV files
//
String _publicUrlFor(String filename) {
  return "http://10.0.2.2:8080/audio/$filename";
}

//
// Serve WAV files
//
Future<Response> _handleAudio(Request request, String filename) async {
  final dir = getPhraseStorageDir();
  final file = File('${dir.path}/$filename');

  if (!file.existsSync()) {
    return Response.notFound('Audio not found');
  }

  final bytes = await file.readAsBytes();
  return Response.ok(
    bytes,
    headers: {'Content-Type': 'audio/wav'},
  );
}

//
// Supported voices
//
Future<Response> _handleVoices(Request request) async {
  final voices = [
    'en-US-GuyNeural',
    'en-US-JennyNeural',
    'en-GB-RyanNeural',
    'en-GB-LibbyNeural',
    'en-AU-NatashaNeural',
  ];

  return Response.ok(
    jsonEncode(voices),
    headers: {'Content-Type': 'application/json'},
  );
}

//
// Single phrase generation
//
Future<Response> _handlePhrase(Request request) async {
  final key = request.url.queryParameters['key'];
  final rawText = request.url.queryParameters['text'];
  final voice = request.url.queryParameters['voice'] ?? 'en-US-JennyNeural';

  if (key == null || rawText == null) {
    return Response(400, body: 'Missing key or text');
  }

  final text = _sanitizeText(rawText);

  final dir = getPhraseStorageDir();
  final safeVoice = voice.replaceAll('-', '_').replaceAll(':', '_');
  final filename = '${key}_$safeVoice.wav';
  final file = File('${dir.path}/$filename');

  if (file.existsSync()) {
    return Response.ok('Cached WAV already exists for $filename');
  }

  final tts = AzureTTS();
  final bytes = await tts.generateWav(text, voice);

  await file.writeAsBytes(bytes);

  return Response.ok('Generated WAV for $filename');
}

//
// Batch generation — THIS IS WHAT THE APP USES
//
Future<Response> _handleBatch(Request request) async {
  final body = await request.readAsString();

  if (body.isEmpty) {
    return Response(400, body: 'Missing JSON body');
  }

  final data = jsonDecode(body);

  final voice = data['voice'] ?? 'en-US-JennyNeural';
  final keys = data['keys'];

  if (keys == null || keys is! List) {
    return Response(400, body: 'Missing or invalid "keys" array');
  }

  final dir = getPhraseStorageDir();
  final safeVoice = voice.replaceAll('-', '_').replaceAll(':', '_');
  final tts = AzureTTS();

  final results = <String, String>{};

  for (final key in keys) {
    if (key is! String) continue;

    final text = _sanitizeText(key);
    final filename = '${key}_$safeVoice.wav';
    final file = File('${dir.path}/$filename');

    // Cached?
    if (file.existsSync()) {
      results[key] = _publicUrlFor(filename);
      continue;
    }

    // Generate new WAV
    try {
      final bytes = await tts.generateWav(text, voice);
      await file.writeAsBytes(bytes);
      results[key] = _publicUrlFor(filename);
    } catch (e) {
      results[key] = 'error: $e';
    }
  }

  return Response.ok(
    jsonEncode(results),
    headers: {'Content-Type': 'application/json'},
  );
}

//
// Clear cache
//
Future<Response> _handleClearCache(Request request) async {
  final dir = getPhraseStorageDir();
  int deleted = 0;

  await for (final entity in dir.list()) {
    if (entity is File && entity.path.endsWith('.wav')) {
      await entity.delete();
      deleted++;
    }
  }

  return Response.ok('Cleared $deleted cached WAV files');
}