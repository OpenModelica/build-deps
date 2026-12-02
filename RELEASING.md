# Versions and maintenance branches

Every image is published as `<os>-<version>-<semver>`, and every add-on as
`<os>-<version>-<addon>-<semver>`, for example `ubuntu-24.04-2.0.0` and
`ubuntu-24.04-cmake-4-2.0.0`. `<semver>` is the `semver` in
[.ci/matrix.yml][ci-matrix] of the branch that CI builds:

- `MAJOR.MINOR` is the next OpenModelica release when the semver is made, e.g.
  `2.0` while the master branch of OpenModelica prepares 2.0.
- `PATCH` counts the changes that can break a user of the images.

Pushes to `main` also publish each image without the `-<semver>` suffix
(`ubuntu-24.04`). These tags always follow `main`.

Users pin the tags with a semver. The master branch of OpenModelica and its
maintenance branches use the same semver until `main` makes a change that can
break one of them.

Git tags do not build images. A tag `v<semver>` only marks the last commit of
a semver on `main`.

## A change that does not break users

For example a new package, add-on or image, or an update of a pinned tool:

1. Edit the Dockerfile and, for a new image or add-on, [.ci/matrix.yml][ci-matrix].
2. Open a PR to `main` and keep `semver` as it is. The PR builds every image
   whose recipe it changes, without a push.
3. Merge. CI rebuilds the changed images and pushes them under the same tags.

The weekly rebuild of `main` also pushes new images under the same tags, with
the updates of the distribution packages.

## A change that can break users

For example a removed package or image, or a new major version of Qt or of a
compiler:

1. Tag the last commit of the current semver and push the tag:

   ```bash
   git tag v2.0.0 <last commit of 2.0.0>
   git push origin v2.0.0
   ```

2. In the PR with the change, also change `semver` in
   [.ci/matrix.yml][ci-matrix]: from `2.0.0` to `2.0.1`, or to `2.1.0` when
   the master branch of OpenModelica now prepares 2.1.
3. Merge. CI publishes the `-2.0.1` tags. An image that the change does not
   touch is not built again: its new tag points at the digest that it already
   has. The `-2.0.0` images do not change.
4. Change the master branch of OpenModelica to the `-2.0.1` tags. Its
   maintenance branches keep `-2.0.0`.

## A change for an old semver

When an OpenModelica maintenance branch needs a change in the images of an old
semver, make a maintenance branch from its tag:

```bash
git checkout -b maintenance/v2.0.0 v2.0.0
git push origin maintenance/v2.0.0
```

Open the PRs against `maintenance/v2.0.0`. Each merge pushes the changed
images as `-2.0.0`. Only `main` publishes the tags without a semver, and only
`main` is rebuilt every week.

## Publish again

Run the [build.yml](./.github/workflows/build.yml) workflow
(`workflow_dispatch`) on the branch to publish:

- **image** — empty for all images, or the base tag of one image
  (e.g. `ubuntu-24.04`).
- **force** (default: on) — build and push also when the published image
  already has the recipe hash of the branch, e.g. to get updated packages.
- **sign** (default: on) — cosign-sign on GHCR the tags whose digest changes.

## Adding a new image

1. For a **new OS**, create the single multi-stage `<os>/Dockerfile` (see
   `apt/Dockerfile`). For a **new version of an existing OS**, no new
   Dockerfile is needed — just add a matrix entry: e.g. a new Ubuntu version
   adds `dockerfile: apt/Dockerfile`, `target: full` and
   `build_args: { DISTRO: ubuntu, VERSION: "<ver>" }`.
2. Add the image to [.ci/matrix.yml](./.ci/matrix.yml).
3. PR → merge.

## Adding an add-on

Add-ons are extra build **stages** in the image's Dockerfile that build `FROM`
the base stage and add exactly one thing:

```dockerfile
FROM full AS my-addon          # `full` is the base stage
# ... install the one extra thing (a pinned toolchain, a source-built lib) ...
```

Then list the stage name under the image's `addons:` in
[.ci/matrix.yml](./.ci/matrix.yml). CI builds it with `--target my-addon` and
publishes `…-my-addon-<semver>` (and `…-my-addon` from `main`). For
single-stage bases add the `full`/base stage name and a `target:` to the entry
first, or split that Dockerfile into stages the same way.

[ci-matrix]: ./.ci/matrix.yml
