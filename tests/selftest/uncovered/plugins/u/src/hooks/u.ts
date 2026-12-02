// Self-test toy check u with fixture gaps: reads config through akConfig and honours HOOK_UNCOVERED=off, but its
// fixtures lack the absent-config and switch cases, so coverage must fail.
// writes: none switch: HOOK_UNCOVERED=off
const akConfig = (_filter: string): void => undefined;

export default function u(): void {
  if (process.env.HOOK_UNCOVERED === "off") return;
  akConfig(".x");
}
