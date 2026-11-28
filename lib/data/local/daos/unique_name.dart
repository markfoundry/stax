/// Thrown by the repositories' `*Unique` writes when another row already
/// uses the name, ignoring case and surrounding whitespace ("Food" vs
/// " food "). [message] is written for the user, so screens can show it
/// as-is.
class DuplicateNameException implements Exception {
  final String noun;
  final String name;

  const DuplicateNameException(this.noun, this.name);

  String get message => 'A $noun named "$name" already exists';

  @override
  String toString() => message;
}

/// What two names are compared by.
String nameKey(String name) => name.trim().toLowerCase();
