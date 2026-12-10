# Changelog

## Unreleased

- Show Finder menus on external volumes mounted under `/Volumes` (USB disks, SD cards, network shares, disk images). The Finder extension now registers the home folder plus every mounted volume and refreshes the list on mount, unmount and rename. `/Volumes/` is added to the app and extension sandbox exceptions so file actions can write there.
- Verified on macOS 27.0 / Apple Silicon with an ad-hoc-signed build: copy path, new file and compress on an external APFS USB disk, and the menu on a disk image mounted after the extension started. 51 core tests passed. macOS 15, Intel, network shares and volume rename remain unverified.

## 0.3.0-beta.2 - 2026-11-14

- Fix community-preview ad-hoc signing to avoid incompatible Hardened Runtime library validation (issue #3); retain project hardening defaults.
- Use the SDK-stable Finder menu image API for Xcode 26 compatibility.
- Add staged-signature checks and a macOS package/test workflow; 27 core tests and packaged startup passed on macOS 15.8.2 / Apple Silicon. Interactive Finder, exact 15.6 and Intel runtime remain unverified.

## 0.3.0-beta.1 - 2026-10-24

- Publish the native action library, editable custom actions and original icon system.
- Add a final setup verification step, with real-menu confirmation and resumable setup.
- Preserve existing outputs during file creation, compression, conversion and rename failures.
- Correct the minimum macOS build target to 15.0 for the app and all embedded code.
- Package both Apple Silicon and Intel binaries with signature, compatibility and DMG checks.
- Update English/Chinese documentation, installation guidance, website metadata and screenshots.
- This is an ad-hoc-signed community preview; macOS 15 / Intel runtime and real Finder integration remain unverified in this release run.

## 0.2.1 - 2026-03-31

- Add optional AI naming/tagging providers and local Apple Vision image actions.
- The published package required macOS 26 despite advertising 15+; superseded by the 0.3.0 preview's corrected build targets.
