import 'dart:convert';

/// A catalog lookup key, never a filesystem path or a user-supplied URL.
typedef PictureReference = ({String word, String? etag});

String encodePictureReference(PictureReference reference) =>
    jsonEncode([1, reference.word, reference.etag]);

PictureReference? decodePictureReference(Object? value) {
  if (value is! String || value.isEmpty) return null;
  try {
    if (jsonDecode(value) case [1, String word, String? etag]) {
      if (word.trim().isNotEmpty &&
          (etag == null || RegExp(r'^(W/)?"[!#-~]{1,256}"$').hasMatch(etag))) {
        return (word: word, etag: etag);
      }
    }
  } on FormatException {
    // Unknown or malformed references must not authorize image replacement.
  }
  return null;
}
