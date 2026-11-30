/** One worktree in ak-cleanup-worktrees' report, as its `<ak-git-notices>` JSON carries it. */
export type AkGitNotice = {
  kind: 'stopped' | 'removed' | 'waiting' | 'decide' | 'unchecked' | 'kept'
  /** The worktree's folder under `worktrees.root`, never an absolute path. */
  name: string
  branch: string
  detail: string
}

declare module 'claude-code' {
  interface PluginState {
    'ak-git': { notices: AkGitNotice[] }
  }
}
