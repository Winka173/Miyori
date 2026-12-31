// How long Google may hold a push, and how it reaches a phone that is asleep.
//
// Every push shows a notice from a real person, so all of them are high
// priority: Android keeps normal ones back while a phone lies still (Doze),
// often for longer than an hour, and a Love Ping that expires in ten minutes
// never arrives. A phone that is off or offline overnight gets the last
// ordinary notice when it wakes. Security alerts are kept apart, so an
// ordinary update cannot replace one.
export function pushDelivery(category: string) {
  const security = category === "security";
  return {
    priority: "HIGH",
    collapseKey: security ? "security" : "partner_updates",
    lifetime: security ? 86400 : 43200,
  } as const;
}
