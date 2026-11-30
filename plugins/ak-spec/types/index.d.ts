/** True while phase0-reminder.ts's last startup found no docs/phases/ and the band is not dismissed. */
export type AkSpecPhase0 = boolean

declare module 'claude-code' {
  interface PluginState {
    'ak-spec': { phase0: AkSpecPhase0 }
  }
}
