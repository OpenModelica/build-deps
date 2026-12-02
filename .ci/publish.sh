#!/usr/bin/env bash
#
# Build one image (base + all its add-ons) and push it to every registry in
# REGISTRIES, skipping the stages that are already published under the same
# recipe hash.
#
# Both registries are fed from a single `docker buildx build`, so an image is
# built once per run and both registries end up with the same digest.
#
# Each stage is pushed as <tag>-<semver>, with the semver of matrix.yml, and
# with MOVING_TAGS=true also as <tag>, its alias. When the alias already holds
# exactly this recipe (the first push after a semver change), the versioned tag
# is added to that digest instead of building an equivalent image. An add-on is
# built on top of the image its parent stage was published as, pinned by
# digest, so the parent's stages are never re-run and the add-on provably
# extends the image it says it does.
#
# Required environment variables:
#   REGISTRIES     Space-separated image repositories, e.g.
#                  "ghcr.io/openmodelica/build-deps docker.openmodelica.org/build-deps"
#   TAG            Base tag of the image, e.g. ubuntu-24.04
#   MOVING_TAGS    "true" to also push the aliases (main only)
#   SIGN           "true" to cosign-sign (keyless OIDC) the versioned tags in
#                  SIGN_REGISTRY whose digest this run changed, else "false".
#                  An alias points at the same digest, so it verifies too.
#   SIGN_REGISTRY  The one repository whose versioned tags are signed (GHCR).
#   FORCE          "true" to rebuild and push regardless of the recipe hash
set -euo pipefail

: "${REGISTRIES:?REGISTRIES is required}"
: "${TAG:?TAG is required}"
SIGN="${SIGN:-false}"
SIGN_REGISTRY="${SIGN_REGISTRY:-}"
FORCE="${FORCE:-false}"

# shellcheck source=.ci/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

resolve_image "${TAG}"

IMAGE_TAGS=()
SIGN_TAGS=()

# Point `dst` at the digest of `src` in every registry. --prefer-index=false
# keeps buildx from wrapping the manifest in an index, which would give `dst` a
# digest of its own.
copy_tag() {
  local src="$1" dst="$2" registry
  for registry in ${REGISTRIES}; do
    echo "Tagging ${registry}:${src} as ${dst} — same digest, no rebuild"
    docker buildx imagetools create --prefer-index=false \
      --tag "${registry}:${dst}" "${registry}:${src}"
  done
}

sign_later() {
  if [[ -n "${SIGN_REGISTRY}" && " ${REGISTRIES} " == *" ${SIGN_REGISTRY} "* ]]; then
    SIGN_TAGS+=("${SIGN_REGISTRY}:$1")
  fi
}

publish_stage() {
  # $1 = stage, $2 = tag, $3 = alias (empty → none), the rest goes to
  # `docker buildx`.
  local stage="$1" tag="$2" alias="$3"
  shift 3
  local registry tag_args=() want
  want="$(context_hash "${stage}")"
  for registry in ${REGISTRIES}; do
    IMAGE_TAGS+=("${registry}:${tag}")
    tag_args+=(--tag "${registry}:${tag}")
    if [[ -n "${alias}" ]]; then
      IMAGE_TAGS+=("${registry}:${alias}")
      tag_args+=(--tag "${registry}:${alias}")
    fi
  done
  if [[ "${FORCE}" != "true" ]]; then
    if tag_current "${want}" "${tag}"; then
      if [[ -n "${alias}" ]] && ! tag_current "${want}" "${alias}"; then
        copy_tag "${tag}" "${alias}"
      else
        echo "Up to date: ${tag} — not rebuilding it"
      fi
      return
    fi
    if [[ -n "${alias}" ]] && tag_current "${want}" "${alias}"; then
      copy_tag "${alias}" "${tag}"
      sign_later "${tag}"
      return
    fi
  fi
  echo "::group::Building ${tag}"
  # --provenance=false: without it buildx wraps every image in an OCI index
  # with an extra attestation manifest, which piles up as untagged versions
  # on GHCR on every push.
  docker buildx build \
    --pull \
    --provenance=false \
    --file "${dockerfile}" \
    "${tag_args[@]}" \
    --label "${HASH_LABEL}=${want}" \
    --cache-from "type=gha,scope=${tag%-"${semver}"}" \
    --push \
    "$@" \
    "${context}"
  echo "::endgroup::"
  sign_later "${tag}"
}

# Common build-args (e.g. UBUNTU_VERSION) apply to every stage.
common_args=()
for kv in ${build_args}; do
  common_args+=(--build-arg "${kv}")
done

# The base image is the image's `target` stage (or the final stage); each
# add-on is a further stage of the same Dockerfile.
# Each add-on is built on the image its parent stage was just published as, so
# it inherits that exact digest rather than re-running the parent's
# instructions; see parent_context_args.
while IFS='|' read -r stage tag alias; do
  target_arg=()
  [ -n "${stage}" ] && target_arg=(--target "${stage}")
  # Command substitution, not a process substitution: parent_context_args exits
  # non-zero when it cannot resolve the parent, and that has to end the run.
  parent_args=()
  parent_out=$(parent_context_args "${stage}") || exit 1
  [ -n "${parent_out}" ] && mapfile -t parent_args <<<"${parent_out}"
  publish_stage "${stage}" "${tag}" "${alias}" \
    "${common_args[@]}" "${target_arg[@]}" "${parent_args[@]}"
done < <(image_stage_tags)

if [ "${SIGN}" = "true" ] && [ "${#SIGN_TAGS[@]}" -gt 0 ]; then
  cert_id="https://github.com/${GITHUB_REPOSITORY}/.github/workflows/build.yml@${GITHUB_REF}"
  for image in "${SIGN_TAGS[@]}"; do
    echo "Signing ${image}"
    COSIGN_EXPERIMENTAL=1 cosign sign --yes --registry-referrers-mode=oci-1-1 "${image}"
    cosign verify \
      --certificate-identity="${cert_id}" \
      --certificate-oidc-issuer="https://token.actions.githubusercontent.com" \
      "${image}" > /dev/null
  done
fi

echo "Tags now current in the registries:"
printf '  %s\n' "${IMAGE_TAGS[@]}"
