# Sandbox

`@korri:sandbox` contributes one launch modifier, `@korri:sandbox/default`.
Korri's config names it `@korri:sandbox`. Its `enabled` is the person's
switch for running a game inside bubblewrap (Core ADR 0015), at any place:
device, system, game, release, profile, and any runner scope.

```yaml
host:
  modifiers:
    '@korri:sandbox':
      enabled: false
```

korrid owns the effect. With no place that sets `enabled`, korrid wraps every
launch except one by a Steam runner (Steam starts its own bubblewrap). korrid
wraps the runner before any modifier composes the plan, so Gamescope stays
outside the sandbox.

`launch.compose` returns the plan unchanged. The sandbox policy (save binds and
the rest of the mount view) is separate work.

An enabled modifier whose plugin is not installed refuses the launch. So
`enabled: true` needs this plugin; `enabled: false` and no record do not.
