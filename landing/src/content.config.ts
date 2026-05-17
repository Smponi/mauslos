import { defineCollection, z } from 'astro:content';

const releases = defineCollection({
  type: 'content',
  schema: z.object({
    version: z.string(),
    date: z.string(),
    title: z.string(),
    type: z.enum(['stable', 'beta', 'alpha']),
    summary: z.string(),
    highlights: z.array(z.string()).optional(),
  }),
});

export const collections = { releases };
