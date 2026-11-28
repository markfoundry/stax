/// Home's greeting: "Hi, Asha" once a name is set, otherwise a time-of-day
/// line from [now] - morning 05:00-11:59, afternoon 12:00-16:59, evening
/// from 17:00 through the small hours.
String greetingFor(DateTime now, {String? name}) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isNotEmpty) return 'Hi, $trimmed';
  final hour = now.hour;
  if (hour >= 5 && hour < 12) return 'Good morning';
  if (hour >= 12 && hour < 17) return 'Good afternoon';
  return 'Good evening';
}
