const wishPriorities = ['Low', 'Normal', 'High'];
const wishStatuses = ['Idea', 'Reserved for later', 'Bought', 'Given'];

Uri? wishLink(String value) {
  if (value.length > 2048 || value.contains(RegExp(r'\s'))) return null;
  final uri = Uri.tryParse(value);
  return uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          !uri.authority.contains('@')
      ? uri
      : null;
}
