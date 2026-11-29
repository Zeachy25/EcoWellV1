// The name check of greeting-clip, apart from index.ts so it can be tested.

/**
 * The name to speak, or null when it is not acceptable: it must start with
 * a letter and contain only letters, marks, spaces, hyphens and
 * apostrophes. It is trimmed and cut to 30 characters.
 */
export function speakableName(value: unknown): string | null {
  const name = String(value ?? "").normalize("NFC").trim().slice(0, 30);
  return /^\p{L}[\p{L}\p{M}' -]*$/u.test(name) ? name : null;
}
