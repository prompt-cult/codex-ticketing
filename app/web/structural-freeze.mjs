/**
 * Freeze parsed JSON recursively at the browser trust boundary.
 * @param {unknown} value
 * @returns {unknown}
 */
export function structuralFreeze(value) {
  if (value === null || typeof value !== "object") return value;
  for (const item of Object.values(value)) structuralFreeze(item);
  return Object.freeze(value);
}
