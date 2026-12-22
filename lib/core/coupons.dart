import 'calendar.dart';
import 'domain.dart';

const couponKind = 'coupon';

enum CouponStatus {
  draft('Coupon draft'),
  available('Available'),
  requested('Redemption requested'),
  redeemed('Redeemed'),
  expired('Expired'),
  archived('Archived');

  const CouponStatus(this.label);
  final String label;
  static CouponStatus? read(Object? value) =>
      values.where((status) => status.name == value).firstOrNull;
}

bool validCoupon(Json data, {bool cloud = false}) {
  final title = data['title'];
  final body = data['body'];
  final expiry = data['expiry'];
  final status = CouponStatus.read(data['status']);
  final date = parseCalendarDay(expiry);
  return data.keys.every(
        const {'title', 'body', 'status', 'expiry'}.contains,
      ) &&
      title is String &&
      title.trim().isNotEmpty &&
      title.runes.length <= 100 &&
      body is String &&
      body.runes.length <= 800 &&
      (expiry == '' ||
          date != null && date.year >= 1900 && date.year <= 2200) &&
      status != null &&
      status != CouponStatus.expired &&
      (!cloud || status != CouponStatus.draft);
}

CouponStatus? couponStatus(Json data, DateTime now) {
  final status = CouponStatus.read(data['status']);
  final expiry = parseCalendarDay(data['expiry']);
  if ((status == CouponStatus.available || status == CouponStatus.requested) &&
      expiry != null &&
      civil(now).isAfter(expiry)) {
    return CouponStatus.expired;
  }
  return status;
}

bool couponCanChange(
  Json from,
  Json to, {
  required bool issuer,
  required DateTime now,
  bool checkExpiry = true,

  /// A coupon in Cloud space stays archived: the server takes no way back.
  bool synced = false,
}) {
  if (!validCoupon(to)) return false;
  final state = CouponStatus.read(to['status']);
  final before = checkExpiry
      ? couponStatus(from, now)
      : CouponStatus.read(from['status']);
  final expiry = parseCalendarDay(to['expiry']);
  if (before == CouponStatus.draft) {
    return issuer &&
        (state == CouponStatus.draft ||
            state == CouponStatus.archived ||
            state == CouponStatus.available &&
                (expiry == null || !expiry.isBefore(civil(now))));
  }
  if (from['title'] != to['title'] ||
      from['body'] != to['body'] ||
      from['expiry'] != to['expiry']) {
    return false;
  }
  return switch ((before, state)) {
    (CouponStatus.available, CouponStatus.requested) => !issuer,
    (CouponStatus.requested, CouponStatus.available) => true,
    (CouponStatus.requested, CouponStatus.redeemed) => issuer,
    (
      CouponStatus.available ||
          CouponStatus.requested ||
          CouponStatus.redeemed ||
          CouponStatus.expired,
      CouponStatus.archived,
    ) =>
      issuer,
    (
      CouponStatus.archived,
      CouponStatus.draft || CouponStatus.available || CouponStatus.redeemed,
    ) =>
      issuer && !synced,
    _ => false,
  };
}

bool validCouponImport(Entry? previous, Entry next, String sender) {
  final incoming = CouponStatus.read(next.data['status']);
  if (next.deleted || incoming == CouponStatus.draft || next.isPrivate) {
    return false;
  }
  final issuer = next.owner == sender;
  if (previous == null) {
    return issuer && incoming == CouponStatus.available;
  }
  // Archived and brought back before this copy ever heard of it.
  if (issuer &&
      previous.data['status'] == incoming?.name &&
      incoming == CouponStatus.available &&
      validCoupon(next.data) &&
      const [
        'title',
        'body',
        'expiry',
      ].every((key) => previous.data[key] == next.data[key])) {
    return true;
  }
  return couponCanChange(
    previous.data,
    next.data,
    issuer: issuer,
    now: next.updated,
    checkExpiry: false,
  );
}

/// A deleted coupon keeps nothing of its words.
bool erasedCoupon(Entry entry) =>
    entry.deleted && entry.data.length == 1 && entry.data['purged'] == true;
