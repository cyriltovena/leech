# Arch Linux packaging (historical example)

The [PKGBUILD](PKGBUILD) pins Leech 0.1.2 and Blood 0.0.22. For current installations, use the [Linux release tarball](../../README.md#linux-release-tarball) when available.

Leech 0.1.9 predates [scripts/build-linux.sh](../../scripts/build-linux.sh). To test the new build path, choose a release that includes the script and follow the [recipe update steps](#update-pkgbuild-for-a-new-release).

The graphical view needs a Vulkan driver and a Wayland or X11 session. On x86-64, Blood 0.0.22 requires x86-64-v3.

## Build the historical example locally

```sh
cd packaging/arch
makepkg -si
```

For clean rebuilds after updating dependencies or `PKGBUILD`, run `makepkg -sCf`. Note that `prepare()` runs `blood pkg fetch` to download the pinned UI dependency from `package.lock`, so builds require network access during `prepare()` (fully offline `makechrootpkg` builds are not yet supported).

## Verify upstream SSH signatures

`makepkg` natively checks PGP signatures (`validpgpkeys`), not OpenSSH Git signatures. Pin Cyril Tovena's signing key in [allowed_signers](allowed_signers) and verify release commits or tags against it:

```sh
# Print the key fingerprint(s) in allowed_signers before trusting it.
# (ssh-keygen -lf cannot read allowed_signers directly because of the principal/options columns.)
awk '!/^[[:space:]]*(#|$)/ {for (i=2; i<NF; i++) if ($i ~ /^(ssh-|ecdsa-|sk-)/) {print $i, $(i+1); break}}' allowed_signers | ssh-keygen -lf -

# Verify a signed commit behind a tag (works for current tags).
git -c gpg.format=ssh -c gpg.ssh.allowedSignersFile="$PWD/allowed_signers" verify-commit "refs/tags/v<version>^{commit}"

# Verify an SSH-signed tag object, if upstream signs the tag itself.
git -c gpg.format=ssh -c gpg.ssh.allowedSignersFile="$PWD/allowed_signers" verify-tag "refs/tags/v<version>"
```

Current tags have two quirks worth knowing:

- `v0.1.1` and `v0.1.2` are unsigned annotated tags pointing to SSH-signed commits, and `v0.1.0-windows.1` is a lightweight tag pointing to an SSH-signed commit. `git verify-tag v0.1.2` reports `error: no signature found`, while `git verify-commit 'v0.1.2^{commit}'` succeeds.
- `v0.1.0` and GitHub pull request merge commits are PGP-signed by GitHub's web-flow key (`B5690EEEBB952194`), not by Cyril's SSH key.

The SSH Ed25519 key used on current commits (such as `v0.1.1^{commit}`, `v0.1.2^{commit}`, and `0ce413d`) has fingerprint `SHA256:d7g4ArY9HMsaflBEPGb+jXdzV2AbG6R0S/oZaQ1EkAw`. On any future key rotation, confirm the new fingerprint independently before updating `allowed_signers`.

If you verify a detached OpenSSH signature outside Git, pass the matching principal and namespace explicitly:

```sh
ssh-keygen -Y verify \
  -f allowed_signers \
  -I <principal> \
  -n git \
  -s <signature-file> < <payload>
```

Use `-n file` for standalone file signatures rather than Git objects.

## Verify Linux release tarballs

Linux release assets published by [.github/workflows/linux-release.yml](../../.github/workflows/linux-release.yml) (via [../../scripts/package-linux-tarball.sh](../../scripts/package-linux-tarball.sh)) are:

- `leech-<version>-linux-x86_64.tar.gz` and `leech-<version>-linux-x86_64.tar.gz.sigstore.json`
- `leech-<version>-linux-arm64.tar.gz` and `leech-<version>-linux-arm64.tar.gz.sigstore.json`
- `SHA256SUMS-linux` and `SHA256SUMS-linux.sigstore.json`

Verify the checksum for the archive you downloaded and its Sigstore build provenance attestation with the GitHub CLI (`gh`):

```sh
sha256sum --ignore-missing -c SHA256SUMS-linux

# Online verification (recommended when signed in with `gh auth login`):
gh attestation verify "leech-<version>-linux-x86_64.tar.gz" \
  --repo cyriltovena/leech \
  --signer-workflow cyriltovena/leech/.github/workflows/linux-release.yml \
  --source-ref "refs/tags/v<version>" \
  --deny-self-hosted-runners

# Offline / unauthenticated verification (e.g. inside clean Arch chroots):
gh attestation verify "leech-<version>-linux-x86_64.tar.gz" \
  --bundle "leech-<version>-linux-x86_64.tar.gz.sigstore.json" \
  --repo cyriltovena/leech \
  --signer-workflow cyriltovena/leech/.github/workflows/linux-release.yml \
  --source-ref "refs/tags/v<version>" \
  --deny-self-hosted-runners
```

Replace `x86_64` with `arm64` on aarch64. Add `--source-digest <commit-sha>` to pin the attestation to the exact commit you verified with `git verify-commit`.

Defaults enforced by `gh attestation verify` include `--predicate-type https://slsa.dev/provenance/v1` and `--cert-oidc-issuer https://token.actions.githubusercontent.com`. Prefer online verification (without `--bundle`): offline verification with `--bundle` checks only the repository and owner names recorded in the certificate when it was issued, so it cannot detect a later rename or re-registration.

## Update PKGBUILD for a new release

1. Verify the new upstream release tag or commit signature (and, for binary packages, verify the release tarball with `gh attestation verify` and `sha256sum` before trusting its digest).
2. Review `package.blood` and `package.lock` in case the pinned Blood toolchain version or UI dependency commit changed.
3. Update `pkgver`, `_commit` and, if it changed, `_bloodver`, then reset `pkgrel=1` in `PKGBUILD`.
4. Refresh integrity checksums with `updpkgsums` (from `pacman-contrib`). Because `updpkgsums` downloads from `source` and accepts whatever it receives, finish step 1 first and inspect `git diff PKGBUILD`.
5. Run a clean build and lint if `namcap` is installed:

   ```sh
   makepkg -sCf
   namcap PKGBUILD leech-*.pkg.tar.*
   ```

6. For an AUR repository, regenerate `.SRCINFO` before committing:

   ```sh
   makepkg --printsrcinfo > .SRCINFO
   ```
