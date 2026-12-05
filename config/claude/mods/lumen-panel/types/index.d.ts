export type Limit = { used: number; resetsAt: number }
export type Snapshot = {
  five: Limit | null
  week: Limit | null
  branch: string
  changes: string[]
  at: number
}

declare module 'claude-code' {
  interface PluginState {
    'lumen-panel': { snap: Shaped<Snapshot> }
  }
}
