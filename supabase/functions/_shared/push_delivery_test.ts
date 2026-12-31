// Runs like billing_core_test.ts:
//   node --experimental-strip-types --test supabase/functions/_shared/push_delivery_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { pushDelivery } from "./push_delivery.ts";

test("a partner's push wakes a dozing phone and outlasts a night", () => {
  for (const category of ["love", "questions", "gifts", "plans", "security"]) {
    const delivery = pushDelivery(category);
    assert.equal(delivery.priority, "HIGH", category);
    assert.ok(delivery.lifetime >= 8 * 3600, category);
  }
});

test("an ordinary update never replaces a security alert", () => {
  assert.notEqual(pushDelivery("love").collapseKey, pushDelivery("security").collapseKey);
});
