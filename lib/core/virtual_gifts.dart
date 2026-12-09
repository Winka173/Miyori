import 'domain.dart';

const virtualGiftKind = 'virtual_gift';
const virtualGiftTitle = 'Virtual gift';

enum GiftArtwork {
  bouquet('Bouquet'),
  heart('Stitched heart'),
  teddy('Little teddy'),
  postcard('Pressed flower card');

  const GiftArtwork(this.label);
  final String label;
  String get asset => 'assets/illustrations/gift-$name.webp';

  static GiftArtwork? fromLabel(Object? label) =>
      values.where((item) => item.label == label).firstOrNull;
}

bool validVirtualGift(Json data) {
  final body = data['body'];
  return data.length == 3 &&
      data['title'] == virtualGiftTitle &&
      GiftArtwork.fromLabel(data['artwork']) != null &&
      body is String &&
      body.runes.length <= 280;
}
