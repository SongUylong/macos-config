import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Thumb } from '../types'

// Previews of pasted images above the prompt (terminal: kitty draws the pictures).
// When "[Image #N]" appears in the draft, the image is still on the clipboard, so a small
// PNG copy is saved from it once and shown; it goes away when the tag is deleted or sent.
// Typing costs one regular expression per change; a process runs only for a new image.
const thumbs = atom({ plugin: 'lumen-thumbs', key: 'thumbs' } as const, [], { shape: 'thumbs-1' })
const TAG = /\[Image #(\d+)\]/g

// Clipboard image -> 320 px PNG. Prints the file path, or nothing when there is no image.
const GRAB = `d="$HOME/.cache/claude-thumbs"; mkdir -p "$d"; find "$d" -name '*.png' -mmin +720 -delete 2>/dev/null
f="$d/$$-$1.png"
osascript -e 'try' -e "set f to open for access POSIX file \\"$f.full\\" with write permission" -e 'write (the clipboard as «class PNGf») to f' -e 'close access f' -e 'end try' >/dev/null 2>&1
[ -s "$f.full" ] || { rm -f "$f.full"; exit 0; }
sips -s format png -Z 320 "$f.full" --out "$f" >/dev/null 2>&1; rm -f "$f.full"
[ -s "$f" ] && printf '%s' "$f"`

let busy = false
let queued: string | null = null
let known = ''

function tags(text: string): number[] {
  const out: number[] = []
  for (const m of text.matchAll(TAG)) {
    const n = Number(m[1])
    if (!out.includes(n)) out.push(n)
  }

  return out
}

async function sync($: EngineInterface, text: string): Promise<void> {
  const want = tags(text)
  const key = want.join(',')
  if (key === known) return
  if (busy) {
    queued = text // a grab is running: look again when it ends

    return
  }
  busy = true
  try {
    const have = await read($, thumbs)
    let next: Thumb[] = have.filter(t => want.includes(t.n))
    const fresh = want.filter(n => !have.some(t => t.n === n))
    // only the newest tag can be what is on the clipboard now
    const newest = fresh[fresh.length - 1]
    if (newest !== undefined) {
      const { stdout } = await $.process.run(['/bin/sh', '-c', GRAB, 'grab', String(newest)])
      const file = stdout.trim()
      if (file !== '') next = [...next, { n: newest, file }]
    }
    next.sort((a, b) => a.n - b.n)
    await update($, thumbs, () => next)
    known = key
  } catch (error) {
    $.ui.log(`lumen-thumbs: ${String(error)}`)
  } finally {
    busy = false
  }
  if (queued !== null) {
    const again = queued
    queued = null
    await sync($, again)
  }
}

export const register: Register = on => {
  on('prompt.change', ($, e, next) => {
    if (e.text.includes('[Image #') || known !== '') void sync($, e.text)

    return next(e)
  }).catch(($, e, next) => next(e))

  // Typing and Backspace arrive here (prompt.change only covers history, clear and fills).
  // With no previews showing this is a single comparison per edit.
  on('prompt.edit', async ($, e, next) => {
    const box = await next(e)
    if (known !== '' || box.text.includes('[Image #')) void sync($, box.text)

    return box
  }).catch(($, e, next) => next(e))

  on('prompt.submit', ($, e, next) => {
    if (known !== '') void sync($, '')

    return next(e)
  }).catch(($, e, next) => next(e))

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.surface !== 'terminal') return next(e)
    const list = await read($, thumbs)
    if (list.length === 0) return next(e)
    const { Box, Text, Image } = $.ui.resolve(e)

    return (
      <Box flexDirection="row">
        {list.slice(-6).map(t => (
          <Box flexDirection="column" marginRight={2}>
            <Box borderStyle="single" borderColor="#6b4fd8">
              <Image source={{ file: t.file, format: 'png' }} columns={14} rows={5} alt={`image ${t.n}`} />
            </Box>
            <Text color="#5ee6ff"> #{t.n}</Text>
          </Box>
        ))}
      </Box>
    )
  })
}
