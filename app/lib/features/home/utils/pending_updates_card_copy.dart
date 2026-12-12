/// Copy do card "Normas para revisar" na home.
String pendingUpdatesHomeCountLabel(int count) {
  if (count <= 0) return '';
  return count == 1 ? '1 norma' : '$count normas';
}
