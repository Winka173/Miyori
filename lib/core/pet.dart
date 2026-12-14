/// Mochi, the couple's cat. It has no state of its own: it reads what the
/// two already share (today's moods, sulks, making up), so both phones show
/// the same cat without another record to sync.
library;

/// Preference: Mochi lives beside the chibis on Today's mood (on by default).
const petSetting = 'pet';

enum PetPose { sit, sleep, happy, sad, hungry, purr }

/// What Mochi does now. Sharing a mood today feeds it (either of you); a
/// sulk or an unsoothed low mood makes it sad; making up makes it hop; at
/// night it sleeps, even when nobody fed it.
PetPose petPose({
  required bool fed,
  required bool upset,
  required bool low,
  required bool forgiven,
  required int hour,
}) {
  if (forgiven) return PetPose.happy;
  if (upset || low) return PetPose.sad;
  if (hour >= 22 || hour < 6) return PetPose.sleep;
  if (!fed) return PetPose.hungry;
  return PetPose.sit;
}

/// How long each of a pose's two drawings stays up.
Duration petBeat(PetPose pose) => switch (pose) {
  PetPose.sleep => const Duration(milliseconds: 1100),
  PetPose.happy || PetPose.purr => const Duration(milliseconds: 320),
  PetPose.hungry => const Duration(milliseconds: 700),
  _ => const Duration(milliseconds: 1600),
};
