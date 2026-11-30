import { expect, test } from 'claude-code/testing'
import type { On } from 'claude-code'

const TAG = '<ak-spec-notices>phase0</ak-spec-notices>'
const BAND = {
  plugin: 'ak-spec',
  component: 'AbovePrompt',
  props: {
    hasSurvey: false,
    isCollapsed: false,
    isWorking: false,
    maxRows: 20,
    bodyColumns: 100,
    scroll: { offset: 0, bodyRows: 19 },
    view: {},
  },
} as const

// The engine beneath: the session's surface, an environment that records writes, the shell hooks' output.
function engine(on: On, surface: 'terminal' | 'desktop', output: string[]) {
  const env: Record<string, string | undefined> = {}
  const seen: (string | undefined)[] = []
  const filled: string[] = []
  on('session.surfaces', () => ({ value: [surface] }))
  on('env.set', (_, e) => {
    env[e.name] = e.value
    return { value: {} }
  })
  on('classic.SessionStart', () => {
    seen.push(env.AK_SPEC_NOTICES)
    return { additionalContext: output }
  })
  on('prompt.fill', (_, e) => {
    filled.push(e.text)
    return { isFilled: true, text: e.text, cursor: e.text.length }
  })
  return { env, seen, filled }
}

test('the phase 0 reminder is a band with how to mute it, and the model never reads the tag', async ($, on) => {
  const { env, seen, filled } = engine(on, 'terminal', ['other hook context', TAG])
  const result = await $.classic.SessionStart({ source: 'startup' })

  expect(seen).toEqual(['module'])
  expect(env.AK_SPEC_NOTICES).toBeUndefined()
  expect(result.additionalContext).toEqual(['other hook context'])

  const ui = await $.ui.mount({ ...BAND, surface: 'terminal' })
  expect((await ui.find({ type: 'Text', text: /No docs\/phases\// }))?.text).toContain('/spec.from-code writes phase 0')
  expect((await ui.find({ type: 'Text', text: /Mute it/ }))?.text).toContain('"spec": {"fromCodeReminder": false}')
  await ui.press({ key: 'run' })
  expect(filled).toEqual(['/spec.from-code'])
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  await ui.unmount()
})

test('dismiss clears the band', async ($, on) => {
  engine(on, 'terminal', [TAG])
  const result = await $.classic.SessionStart({ source: 'startup' })
  expect(result.additionalContext).toEqual([])

  const ui = await $.ui.mount({ ...BAND, surface: 'terminal' })
  await ui.press({ key: 'dismiss' })
  expect(await ui.find({ type: 'Text', text: /docs\/phases/ })).toBeUndefined()
  await ui.unmount()
})

test('no reminder from the script: no band', async ($, on) => {
  engine(on, 'terminal', [])
  await $.classic.SessionStart({ source: 'startup' })
  const ui = await $.ui.mount({ ...BAND, surface: 'terminal' })
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  await ui.unmount()
})

test('another surface keeps the plain systemMessage: no env set, no band', async ($, on) => {
  const { seen } = engine(on, 'desktop', [])
  await $.classic.SessionStart({ source: 'startup' })
  expect(seen).toEqual([undefined])
  const ui = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await ui.find({ type: 'Button' })).toBeUndefined()
  await ui.unmount()
})
