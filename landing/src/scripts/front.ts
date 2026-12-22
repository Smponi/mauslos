// What the two entry scripts share: the stage (only on the home page) and the sentences for screen readers.
import type { Take } from './take/index.ts';

export const front: { take: Take | null } = { take: null };

const sentences = JSON.parse(document.body.dataset.say ?? '{}') as Record<string, string>;
export const sentence = (what: string, x: string | number = ''): string => (sentences[what] ?? '').replace('{x}', String(x));
