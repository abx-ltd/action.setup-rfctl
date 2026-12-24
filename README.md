# Set up rfci

A GitHub Action that installs **rfci**, rfctl for CI jobs, from a release of
[rfctl](https://github.com/riverbase-io/rust.rfctl-command) (the RFX infrastructure operator tool).
After it, a job runs rfctl's commands on the repository's `.config/rfctl.toml`:

```yaml
jobs:
  dns:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - uses: riverbase-io/action.setup-rfctl@v1
        with:
          token: ${{ secrets.RFCTL_TOKEN }}

      # What rfci sees: the realm, the config files and their problems.
      - run: rfci info
      - run: rfci --realm rfx-dev domain --zone example.com dns-diff
        env:
          RFCTL_CLOUDFLARE_API_TOKEN: ${{ secrets.CLOUDFLARE_API_TOKEN }}
```

rfci is in the same release tarball as rfctl, from rfctl 1.0.0 on. It runs the same commands,
from the same config files and `RFCTL_*` variables, with two differences:

- **no colors**, whatever `[ui].color` says, and `NO_COLOR=1` for the programs it runs; it
  has no `--color`;
- **none of the commands for a person at a terminal**: `tui`, `serve`, `doctor`, `upgrade`,
  `completion`, `skills`, `config edit` and `config migrate` are refused, and name the
  `rfctl` command to run at a terminal instead.

A verb that applies (`!`) or destroys (`!!`) asks first, as in rfctl, and a job has no one
to answer: without `--yes` (or `RFCTL_YES=1`) it stops with `GRD-001` and does nothing. Give
`--yes` to the step that runs such a verb:

```yaml
      - run: rfci --realm rfx-dev --yes domain --zone example.com dns-push
```

rfctl's reference page for rfci is `docs/reference/022.rfci.md` in its repository.

## Inputs

| Input | Default | Meaning |
|-------|---------|---------|
| `token` | required | A token that can read the releases of `repository`. |
| `version` | `latest` | The rfctl release to install from, such as `1.0.0`, or `latest`. A version before 1.0.0, which has no rfci, is refused. |
| `tools` | `rfci` | The binaries to install, separated by spaces or commas: `rfci`, `rfctl`, or `rfci rfctl`. |
| `repository` | `riverbase-io/rust.rfctl-command` | The GitHub repository whose releases hold the tarballs. |
| `require-checksum` | `true` | `true` installs a tarball only when the release has its `<tarball>.sha256` and the tarball matches it. `false` installs one whose release has no `.sha256`, with a warning. A tarball that does not match its `.sha256` is never installed. |

## Output

| Output | Meaning |
|--------|---------|
| `version` | The rfctl version that was installed. |

## The token

rfctl's repository is private, and the job's own `GITHUB_TOKEN` reads only the repository
the workflow runs in. Pass a token that can read rfctl's releases: a fine-grained personal
access token, or a GitHub App installation token, with **Contents: read** on
`riverbase-io/rust.rfctl-command`. Store it as a secret (`RFCTL_TOKEN` above). The action uses it
for the download only, and does not export it to later steps.

The secrets the job's verbs need (a Cloudflare token, a registry token) are rfctl's
`RFCTL_*` variables, set on the steps that need them from the repository's secrets, never
in a committed `.config/rfctl.toml`.

## What it does on the runner

1. Downloads `rfctl-<version>-<arch>-<os>.tar.gz` and its `.sha256` from the release
   `release/rfctl/<version>` of `repository`, with `gh`. A release with no tarball for the
   runner fails the step and lists what the release holds.
2. Checks the tarball against the `.sha256`. A mismatch fails the step, and so does a
   `.sha256` the action cannot read, or none (unless `require-checksum: false`). Nothing is
   installed then.
3. Puts the binaries `tools` names in `$RUNNER_TEMP/setup-rfctl/bin`, which it adds to
   `PATH` for the steps after it, and runs each one's `--version`.

It writes nothing outside `$RUNNER_TEMP/setup-rfctl`, which the runner empties after the
job: no git or ssh config, no file in the runner's home.

## Requirements

- `gh`, `tar` and `sha256sum` (or `shasum`) on the runner. GitHub-hosted runners have them.
- A runner rfctl has a build for: Linux `x86_64` or `aarch64`, macOS `aarch64`. There is
  none for an Intel macOS runner or for Windows.
- A Linux build needs glibc 2.39 or newer: Ubuntu 24.04 and later, so `ubuntu-latest`,
  `ubuntu-24.04` and `ubuntu-24.04-arm` run it. rfctl's release builds both `x86_64-linux` and
  `aarch64-linux` on Ubuntu 24.04, and fails a build that needs a newer glibc. On an older
  runner the step fails at `rfci --version`.

## Versions

`@v1` is the latest `v1.x.y` release of this action, and moves to each one; `@v1.0.0`, or
a commit, stays where it is. A change that breaks a workflow comes as `v2`. The `version`
input chooses the rfctl release, and is separate from it.
