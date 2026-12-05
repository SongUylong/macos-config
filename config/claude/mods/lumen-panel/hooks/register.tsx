import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Limit, Snapshot } from '../types'

// Lumen side panel: usage limits (the numbers the status line saves) and git changes.
// Opened with /lumen. It refreshes when you send a prompt and after each tool call, never on a timer.
const PANE = 'lumen'
const EMPTY: Snapshot = { five: null, week: null, branch: '', changes: [], at: 0 }
const snap = atom({ plugin: 'lumen-panel', key: 'snap' } as const, EMPTY, { shape: 'snap-1' })

const GOLD = '#ffc857', LAV = '#b9a6ff', DIM = '#8a7cc4', GREEN = '#7cf29a', RED = '#ff5d73', CYAN = '#5ee6ff'

const SCRIPT = `f=personal; case "$CLAUDE_CONFIG_DIR" in *claude-company*) f=company;; esac
cat "$HOME/.cache/sketchybar/claude_live_$f.json" 2>/dev/null || echo '{}'
echo
echo "@@$(git --no-optional-locks symbolic-ref --short HEAD 2>/dev/null)"
git --no-optional-locks status --porcelain 2>/dev/null | head -40`

function limit(raw: unknown): Limit | null {
  if (typeof raw !== 'object' || raw === null) return null
  const o = raw as { utilization?: unknown; resets_at?: unknown }
  if (typeof o.utilization !== 'number') return null

  return { used: Math.round(o.utilization), resetsAt: typeof o.resets_at === 'number' ? o.resets_at : 0 }
}

function left(resetsAt: number, now: number): string {
  const d = Math.floor(resetsAt - now / 1000)
  if (resetsAt === 0) return ''
  if (d <= 0) return 'now'
  if (d >= 86400) return `${Math.floor(d / 86400)}d ${Math.floor((d % 86400) / 3600)}h`
  if (d >= 3600) return `${Math.floor(d / 3600)}h ${String(Math.floor((d % 3600) / 60)).padStart(2, '0')}m`

  return `${Math.floor(d / 60)}m`
}

let last = 0

async function refresh($: EngineInterface): Promise<void> {
  const now = Date.now()
  if (now - last < 5000) return
  last = now
  try {
    const { stdout } = await $.process.run(['/bin/sh', '-c', SCRIPT])
    const cut = stdout.indexOf('\n@@')
    const head = cut < 0 ? stdout : stdout.slice(0, cut)
    const rest = cut < 0 ? [] : stdout.slice(cut + 3).split('\n')
    let usage: { five_hour?: unknown; seven_day?: unknown } = {}
    try { usage = JSON.parse(head.trim() || '{}') } catch { usage = {} }
    const next: Snapshot = {
      five: limit(usage.five_hour),
      week: limit(usage.seven_day),
      branch: rest[0] ?? '',
      changes: rest.slice(1).filter((l: string) => l.trim() !== ''),
      at: now,
    }
    await update($, snap, () => next)
  } catch (error) {
    $.ui.log(`lumen-panel: ${String(error)}`)
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({ name: 'lumen', description: 'Open the Lumen panel: usage limits and git changes' })
    // The panel opens only when asked for with /lumen (it used to open in every session).

    return next(e)
  })

  on('command.run', { command: 'lumen' }, async $ => {
    last = 0
    await refresh($)
    await $.ui.open({ id: PANE, title: 'Lumen' })

    return { text: 'Lumen panel opened.' }
  })

  on('prompt.submit', async ($, e, next) => {
    void refresh($)

    return next(e)
  })

  on('tool.call', async ($, e, next) => {
    const ran = await next(e)
    void refresh($)

    return ran
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const s = await read($, snap)
    const now = Date.now()
    const rows = Math.max(3, (e.viewport?.rows ?? 30) - 12)

    const meter = (label: string, l: Limit | null) => {
      if (l === null) {
        return <Text color={DIM}>{label.padEnd(5)} no data yet</Text>
      }
      const cells = 12
      const lit = Math.min(cells, Math.max(l.used > 0 ? 1 : 0, Math.round((l.used * cells) / 100)))
      const col = l.used >= 80 ? RED : l.used >= 50 ? GOLD : GREEN

      return (
        <Box flexDirection="row">
          <Text color={LAV}>{label.padEnd(5)} </Text>
          <Text color={col}>{'▰'.repeat(lit)}</Text>
          <Text color={DIM}>{'▱'.repeat(cells - lit)}</Text>
          <Text bold> {String(l.used).padStart(3)}% </Text>
          <Text color={CYAN}>{left(l.resetsAt, now)}</Text>
        </Box>
      )
    }

    return (
      <Box flexDirection="column">
        <Text color={GOLD} bold>USAGE</Text>
        {meter('5h', s.five)}
        {meter('week', s.week)}
        <Text> </Text>
        <Text color={GOLD} bold>GIT {s.branch === '' ? '' : `· ${s.branch}`}</Text>
        {s.branch === '' && <Text color={DIM}>not a git folder</Text>}
        {s.branch !== '' && s.changes.length === 0 && <Text color={GREEN}>clean</Text>}
        {s.changes.slice(0, rows).map(line => (
          <Box flexDirection="row">
            <Text color={line.startsWith('??') ? CYAN : line.includes('D') ? RED : GOLD}>{line.slice(0, 2)} </Text>
            <Text>{line.slice(3)}</Text>
          </Box>
        ))}
        {s.changes.length > rows && <Text color={DIM}>… {s.changes.length - rows} more</Text>}
      </Box>
    )
  })
}
