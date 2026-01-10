// Rainbow column hues from GridColors.swift
export const columnHues = [
  0,    // Red
  29,   // Orange
  54,   // Yellow-Orange
  79,   // Yellow
  126,  // Green
  180,  // Cyan
  209,  // Blue
  252,  // Purple
  288,  // Magenta
  324,  // Pink
] as const;

export const columnColors = columnHues.map(
  (hue) => `hsl(${hue}, 60%, 70%)`
);

export const columnColorsGlass = columnHues.map(
  (hue) => `hsla(${hue}, 60%, 70%, 0.15)`
);

// App accent colors
export const colors = {
  cyan: 'hsl(180, 100%, 50%)',
  orange: 'hsl(30, 100%, 50%)',
  bgDark: 'hsl(220, 20%, 8%)',
  bgSurface: 'hsl(220, 20%, 12%)',
  bgElevated: 'hsl(220, 20%, 16%)',
  textPrimary: 'hsl(0, 0%, 98%)',
  textSecondary: 'hsl(0, 0%, 70%)',
  textMuted: 'hsl(0, 0%, 50%)',
} as const;
