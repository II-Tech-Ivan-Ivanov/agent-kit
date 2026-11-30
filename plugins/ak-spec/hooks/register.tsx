// ak-spec hooks module (Claude Code >= 2.1.287): draws phase0-reminder.ts's "no docs/phases/" line as a band
// above the prompt, with how to mute it. AK_SPEC_NOTICES=module, set only while the shell hooks run, makes the
// script send a tag in additionalContext instead of its systemMessage; this module strips the tag, so the line
// never shows twice and the model never reads it.
import { atom, read, update } from 'claude-code'
import type { Register } from 'claude-code'

const phase0 = atom({ plugin: 'ak-spec', key: 'phase0' } as const, false)
const TAG = '<ak-spec-notices>phase0</ak-spec-notices>'

export const register: Register = on => {
  on('classic.SessionStart', async ($, e, next) => {
    // Off the terminal the script's plain systemMessage stays.
    if (e.source !== 'startup' || (await $.session.surfaces())[0] !== 'terminal') return next(e)
    await $.env.set('AK_SPEC_NOTICES', 'module')
    let result
    try {
      result = await next(e)
    } finally {
      await $.env.set('AK_SPEC_NOTICES', undefined)
    }
    const all = result.additionalContext ?? []
    const found = all.some(text => text.includes(TAG))
    const context = all.flatMap(text => {
      if (!text.includes(TAG)) return [text]
      const rest = text.replace(TAG, '').trim()
      return rest ? [rest] : []
    })
    await update($, phase0, () => found)
    return result.additionalContext ? { ...result, additionalContext: context } : result
  }).catch(($, e, next) => next(e)) // a failure here never holds up the session start

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey || !(await read($, phase0))) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const close = () => update($, phase0, () => false)

    return (
      <Box flexDirection="column">
        <Box flexDirection="row">
          <Text>
            <Text bold color="claude">
              agent-kit
            </Text>{' '}
            <Text color="suggestion">◇</Text> No docs/phases/ here: /spec.from-code writes phase 0 (how the system
            works today) from the code.{' '}
          </Text>
          <Button
            key="run"
            label="/spec.from-code"
            variant="primary"
            onPress={async () => {
              await $.prompt.fill({ text: '/spec.from-code' })
              await close()
            }}
          />
          <Button key="dismiss" label="Dismiss" role="dismiss" onPress={close} />
        </Box>
        <Text dimColor>
          {'  '}Mute it: "spec": {'{'}"fromCodeReminder": false{'}'} in .agent-kit/config.json
        </Text>
      </Box>
    )
  })
}
