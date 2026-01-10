// Grid Mode key mappings (from GridTypes.swift)
export const COLUMN_KEYS = ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ';'] as const;

export const CELL_KEYS = [
  // Row 0: Q W E R T Y U I O P
  'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P',
  // Row 1: A S D F G H J K L ;
  'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ';',
  // Row 2: Z X C V B N M , . /
  'Z', 'X', 'C', 'V', 'B', 'N', 'M', ',', '.', '/',
] as const;

// Grid dimensions for demo (simplified)
export const GRID_COLUMNS = 10;
export const GRID_ROWS = 6;

// Pricing
export const PRICING = {
  monthly: {
    price: 2.99,
    currency: '€',
    period: 'month',
  },
  yearly: {
    price: 24,
    currency: '€',
    period: 'year',
    monthlyEquivalent: 2,
    savings: 33,
  },
} as const;

// Keybindings for demo
export const KEYBINDINGS = {
  gridMode: 'G',
  hintMode: 'F',
  click: 'Space',
  rightClick: 'E',
  cancel: 'Escape',
  vim: {
    left: 'H',
    down: 'J',
    up: 'K',
    right: 'L',
  },
} as const;
