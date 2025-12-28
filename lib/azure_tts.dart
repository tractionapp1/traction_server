import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:dotenv/dotenv.dart';

class AzureTTS {
  final DotEnv env = DotEnv()..load();

  Future<Uint8List> generateWav(String text, String voice) async {
    final key = env['AZURE_KEY'];
    final region = env['AZURE_REGION'];

    if (key == null || region == null) {
      throw Exception('Azure TTS key or region missing');
    }

    final url = Uri.parse(
      'https://$region.tts.speech.microsoft.com/cognitiveservices/v1',
    );

    final ssml = '''
<speak version="1.0" xml:lang="en-US">
  <voice name="$voice">$text</voice>
</speak>
''';

    final response = await http.post(
      url,
      headers: {
        'Ocp-Apim-Subscription-Key': key,
        'Content-Type': 'application/ssml+xml',
        'X-Microsoft-OutputFormat': 'riff-16khz-16bit-mono-pcm',
      },
      body: ssml,
    );

    if (response.statusCode != 200) {
      throw Exception(
        'Azure TTS failed: ${response.statusCode} ${response.body}',
      );
    }

    return response.bodyBytes;
  }
}