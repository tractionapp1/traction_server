import 'dart:io';
import 'package:path/path.dart' as p;

/// Returns the full path to the phrase storage directory.
Directory getPhraseStorageDir() {
  final dir = Directory(p.join(Directory.current.path, 'storage', 'phrases'));
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
  return dir;
}