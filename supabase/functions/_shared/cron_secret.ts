export async function equalSecret(candidate: string, secret: string) {
  const encoder = new TextEncoder();
  const [first, second] = await Promise.all([candidate, secret].map(async (value) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)))
  ));
  let difference = 0;
  for (let index = 0; index < first.length; index++) difference |= first[index] ^ second[index];
  return difference === 0;
}
