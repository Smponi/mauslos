// Places on the map, in display points. The summit is the centre of the grid cell J, O.
import { DISPLAY } from './camera.ts';
import type { Vec2, Vec3 } from './math.ts';

export const LEVELS = 34;
export const HEIGHT = 640;
export const GOAL = { col: 6, row: 8 }; // J, O
export const SUMMIT: Vec2 = [(GOAL.col + 0.5) * (DISPLAY.w / 10), (GOAL.row + 0.5) * (DISPLAY.h / 30)];
export const LAKE: Vec2 = [700, 812];
export const HUT: Vec2 = [812, 742];
/** The front window, and the button in the letter that the map grows out of. */
export const WINDOW = { x: 86, y: 72, w: 1340, h: 862, r: 26 };
export const OPEN: Vec2 = [1018, 551];
/** Flags and trail, in linear light. */
export const ORANGE: Vec3 = [1, 0.235, 0.01];
