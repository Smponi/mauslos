interface ImportMetaEnv {
  readonly PUBLIC_DOWNLOAD_URL?: string;
  readonly PUBLIC_SOURCE_URL?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
