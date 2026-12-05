export type Thumb = { n: number; file: string }

declare module 'claude-code' {
  interface PluginState {
    'lumen-thumbs': { thumbs: Shaped<Thumb[]> }
  }
}
