// Hint label generation for Hint Mode
// Used by both HintModeOverlay and PageHintMode

const HINT_CHARS = 'ASDFGHJKL';

/**
 * Generate hint labels (A, S, D, F, ... AA, AS, AD, ...)
 * Single character labels first, then two character combinations
 */
export function generateHintLabels(count: number): string[] {
  const labels: string[] = [];

  // Single character labels first
  for (let i = 0; i < HINT_CHARS.length && labels.length < count; i++) {
    labels.push(HINT_CHARS[i]);
  }

  // Two character labels
  for (let i = 0; i < HINT_CHARS.length && labels.length < count; i++) {
    for (let j = 0; j < HINT_CHARS.length && labels.length < count; j++) {
      labels.push(HINT_CHARS[i] + HINT_CHARS[j]);
    }
  }

  return labels;
}
