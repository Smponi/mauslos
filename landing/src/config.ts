/**
 * The only place for outward links. Every value can be set at build time through env vars
 * (see README § Placeholders); unset values fall back to clearly marked placeholders.
 */

const env = import.meta.env;

/** Where the "Download" buttons point. PLACEHOLDER until the first public build is hosted. */
export const DOWNLOAD_URL: string = env.PUBLIC_DOWNLOAD_URL ?? '';

/** Optional link to the source code. Hidden everywhere while empty. */
export const SOURCE_URL: string = env.PUBLIC_SOURCE_URL ?? '';

/** True while the download link is still the placeholder. */
export const DOWNLOAD_IS_PLACEHOLDER = DOWNLOAD_URL === '';

/** Fallback target while there is no download: the install section explains the status. */
export const downloadHref = (installAnchor: string): string => (DOWNLOAD_IS_PLACEHOLDER ? installAnchor : DOWNLOAD_URL);


/** As in docs/user/quick-start.md. */
export const HOMEBREW = 'brew install --cask smponi/tap/mauslos';
