# NovaOS

**NovaOS** is a custom Arch Linux-based operating system built with `archiso`. It prioritizes modular build plumbing, reproducible verification gates, and clean workspace discipline over unverified desktop "ricing."

> **Current State:** Strictly a **headless TTY/CLI foundation**. There is **no desktop environment**, no display manager, no graphical session, and no GUI/theme layer shipped in the baseline build yet.

---

## Core Focus & Main Feature

* **Primary Focus — Modular `archiso` Build Plumbing:** The main thing this project focuses on is keeping the OS build system clean, isolated, and repeatable—separating profile definitions, package lists, overlays, and build scripts so edits don't break unrelated parts of the image.
* **Signature Feature — Gate-Driven Verification (`gate()`):** Builds are designed around explicit verification checks and integrity validation before anything is trusted or promoted, catching broken mounts, init issues, and configuration drift early.
* **Secondary Focus — Headless-First Bring-Up:** Verifying kernel, initramfs, and base system behavior in a pure text/TTY environment before any graphical stack enters the picture.
* **Release Hygiene:** Pairing GitHub releases with explicit checksum manifests, verification notes, and structured metadata so artifacts stay traceable.

---

## Philosophy & Engineering Principles

* **Headless first, GUI second:** Kernel, initramfs, mount logic, and base packages are proven in text mode before graphical layers can hide boot regressions.
* **Modular `archiso` plumbing:** Profile layout, package manifests, overlays, and build hooks are kept separated so changes stay isolated instead of turning into one fragile script.
* **Gate-driven releases:** Builds are expected to pass `gate()` checks and checksum verification before being treated as credible release candidates.
* **Signal over noise:** Release artifacts, checksums, roadmaps, and regression logs stay separated from ad-hoc screenshots and unverified builds.

---

## Architecture & Development Stages

### Headless Foundation (Current Baseline)
* **TTY / CLI baseline:** Boots into a text-mode environment with no desktop stack attached.
* **Core `archiso` layout:** Clean directory boundaries, modular profile structure, and repeatable build entrypoints.
* **Initial boot verification:** Sanity checks for early boot, mount behavior, and baseline system bring-up.
* **Gate readiness:** Groundwork for `gate()` checks to catch broken builds early.

### Desktop & Memory Layer (Upcoming Target)
* **Memory & swap tuning:** `zram-generator` configured with `zstd` compression.
* **Application & runtime integration:** `bazaar` and `sober` support.
* **Minimal desktop profile:** Lightweight XFCE setup layered on top of a verified base.
* **Stricter gates:** Tighter `gate()` checks covering post-change regressions.

### Automation & Reproducibility (Long-Term Direction)
* Automated `sha256sum` release manifests and CI/CD packaging.
* Stronger reproducibility guarantees across ISO builds.
* Broader regression coverage and documentation polish.

---

## Bundle & Repository Structure

The current release bundle (`files.zip`, 1,643,789 bytes uncompressed across 5 entries) packages the archive, visual preview, verification guide, checksum file, and machine-readable manifest together:

```text
novaos/
├── README.md
├── LICENSE
├── files.zip                     # Release bundle (1,705,999 bytes compressed)
│   ├── novaos-v0.2.tar.gz        # Core archive (1,524,987 bytes)
│   ├── boot-preview.png          # Boot state capture (112,813 bytes)
│   ├── VERIFY-v0.2.md            # Verification steps & notes (3,565 bytes)
│   ├── novaos-v0.2.tar.gz.sha256 # SHA-256 checksum file (85 bytes)
│   └── novaos-v0.2.manifest.json # Structured build manifest (2,339 bytes)
├── profile/                      # archiso profile definition & package lists
├── airootfs/                     # Overlay files & system configuration
└── scripts/                      # Build entrypoints, hooks, and gate() helpers
```[cite: 5]

---

## Verification & Integrity Checks

Extract `files.zip`, read `VERIFY-v0.2.md` and `novaos-v0.2.manifest.json`, and verify the archive against its published checksum before booting hardware or VMs[cite: 5]:

```bash
sha256sum -c novaos-v0.2.tar.gz.sha256
