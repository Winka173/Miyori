import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_plans.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/fortune_cookie.dart';
import 'package:miyori/core/partner_care.dart';
import 'package:miyori/core/passport.dart';
import 'package:miyori/core/backup.dart';

void main() {
  test(
    'partner profile sharing is bounded and keeps sensitive fields off cloud',
    () {
      final private = {
        'title': partnerCareTitle,
        'food': 'Cơm tấm',
        'allergies': 'Peanuts',
        'boundaries': 'Personal',
        'gifts': '',
      };
      expect(validPartnerCare(private, private: true), isTrue);
      expect(validPartnerCare(private), isFalse);
      expect(
        cloudPlanPayload(partnerCareKind, {...private}..remove('gifts')),
        isNull,
      );
      final shared = {'title': partnerCareTitle, 'food': 'Cơm tấm'};
      expect(cloudPlanPayload(partnerCareKind, shared), shared);
      expect(
        cloudPlanPayload(partnerCareKind, {...shared, 'location': 'private'}),
        isNull,
      );
      final own = Entry(
        id: uuid.v4(),
        owner: uuid.v4(),
        kind: privateCareKind,
        data: private,
        updated: DateTime.utc(2026, 12, 9),
        operation: uuid.v4(),
        scope: 'private',
      );
      expect(canTransfer(own), isFalse);
    },
  );
  test(
    'passport pairs source identity and limits cloud records to shared text',
    () {
      final visit = {
        'title': 'Ga Đà Lạt',
        'city': 'Đà Lạt',
        'country': 'Việt Nam',
        'body': 'Mưa sáng',
        'stamp': PassportStamp.mountain.label,
        'date': '2024-02-29',
      };
      expect(passportCloudPayload({...visit, 'media': []}), visit);
      expect(validPassport({...visit, 'date': '2026-02-29'}), isFalse);
      expect(validPassport({...visit, 'source': uuid.v4()}), isFalse);
      final linked = {...visit, 'source': uuid.v4(), 'sourceKind': 'memory'};
      expect(validPassport(linked), isTrue);
      expect(passportCloudPayload(linked), isNull);
      expect(
        passportCloudPayload({
          ...visit,
          'media': ['sample.jpeg'],
        }),
        isNull,
      );
    },
  );
  test('fortune messages are bilingual and a full rotation has no repeats', () {
    final day = DateTime(2026, 12, 9);
    final today = fortuneForDay(day);
    expect(fortuneForDay(DateTime(2026, 12, 9, 23, 59)), today);
    var current = today;
    final ids = <String>{};
    for (var i = 0; i < fortunes.length; i++) {
      current = nextFortune(day, current.id);
      expect(ids.add(current.id), isTrue);
      expect(current.en, isNotEmpty);
      expect(current.vi, isNotEmpty);
    }
    expect(current, today);
    expect(fortuneWithId('unknown'), isNull);
  });
}
