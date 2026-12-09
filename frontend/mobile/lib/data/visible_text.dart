// Zero-width and bidirectional control characters (U+200B-200F,
// U+202A-202E, U+2066-2069, U+FEFF) draw nothing or reorder the text around
// them, so a name containing them can look like another name or like nothing.
final _invisible = RegExp('[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]');

/// [text] without invisible control characters, trimmed.
String visibleText(String text) => text.replaceAll(_invisible, '').trim();
