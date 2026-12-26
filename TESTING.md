# Verification

Tested December 20, 2026 using the pinned upstream release binaries on the ChatGPT Linux execution environment.

| Check | Result |
|---|---|
| Bash parser, installer and source retrieval script | Pass |
| x86Sim v0.18.0 AppImage SHA-256 against upstream release | Pass |
| Caddy v2.11.9 tarball SHA-512 against upstream release | Pass |
| x86Sim actual AppImage compatibility check | Ran successfully; local available storage was too small for the Apple runtime; optional host warnings |
| Verified AppImage extraction of Darling helper, ID and runtime tree | Pass |
| Exact Caddy public-IP config adapted and validated with actual Caddy binary | Pass; JSON ACME issuer explicitly selects `shortlived` |
| Actual browser hub start and owner token lookup | Pass |
| Caddy reverse proxy smoke test, real hub, local HTTP | Pass; no password = 401, password but no x86Sim token = 401 on owner API, both = 200 with owner permission |
| Apple runtime, iPhone boot, gesture/device controls, IPA install, screenshot | Not tested here; requires authorised Apple runtime and a suitable host |
| Fresh VPS root install, systemd services, provider firewall and public ACME issuance/renewal | Not tested here; new public Ubuntu VPS is required |

No Apple binaries were downloaded or redistributed. Source documentation confirms the available device actions and model-specific rounded device bezel; those actions have not been exercised against a running iPhone here. The public-IP certificate configuration was validated, not actually issued for a third-party IP.

## Regression tests and observed VPS results, 26 December 2026

| Check | Result |
|---|---|
| Bash syntax: installer and two shell regression tests | Pass |
| Runtime retry wrapper (mocked CLI and delays) | Pass: immediate success; transient failures; 20-attempt exhaustion; cancellation |
| Local installed-runtime detection (mocked inventory) | Pass: exact build is reused; different build triggers fetch; inventory failure refuses a download |
| Password change (temporary directory, mocked Caddy and systemd) | Pass: literal symbols, spaces and Unicode preserved; root-only credential file permissions; empty/control/overlong input rejected; failed validation and restart preserve old credentials |
| Website password rotation on actual VPS | Not tested yet |
| iPhone 18 Pro Max | Pass on replacement VPS: manually created `waqaar-max`, reached home screen, opened Settings in GUI |

Run local regression tests from the repository root:

```bash
bash -n install.sh && bash -n tests/runtime-retries.sh && bash -n tests/password-change.sh
bash tests/runtime-retries.sh
bash tests/password-change.sh
```

Observed on the replacement VPS, from user-provided redacted facts: the hub launched and showed an HTTPS authentication prompt; iOS 27.2 (24B8117) reached 100% after several curl exit-56 interruptions and resumed downloads. A 7-Zip skipped-link warning was followed by framework extraction of 113 frameworks. The manual loop redundantly downloaded again on successful fetch; the second fetch was interrupted and the runtime was reused. The original iPhone 17 Pro was created and reported CPU rendering and `starting`. The separately created iPhone 18 Pro Max later booted to its home screen and GUI Settings opened; full gesture testing, IPA installation, certificate renewal and the new password command remain unverified on this VPS. No credentials or server addresses are recorded here.

## Performance upgrade regression checks, 26 December 2026

| Check | Result |
|---|---|
| Temporary CLI boot retention settings | Both `X86SIM_JETSAM_APP=300` and `X86SIM_JETSAM_LAST=600` confirmed in the running jetsam process environment on the replacement VPS |
| Settings launch timing | Forced fresh CLI launch 9.728 s; retained process 3.846 s, including command/wait overhead; not a controlled GUI benchmark |
| Bash syntax, installer and all three shell tests | Pass |
| Generated wrapper, systemd drop-in, override propagation, repeated installation, incompatible flags | Pass (temporary files, mocked runuser; no privileged system changes) |
| Existing runtime reuse and password change regressions | Pass (mocked) |
| Persistent upgrade on actual VPS; fresh device Fast fidelity | Not yet tested end-to-end; verify after upgrading and rebooting the device |

Run:

```bash
bash -n install.sh
bash tests/performance-defaults.sh
bash tests/runtime-retries.sh
bash tests/password-change.sh
```

## Repeat smoke test without Apple runtime

Download x86Sim v0.18.0 AppImage and Caddy v2.11.9 for Linux x86_64 from the upstream release pages. Verify their checksums against `install.sh`; then run as an ordinary Linux user:

```bash
bash -n install.sh
python3 tests/smoke.py /path/to/x86sim-0.18.0-x86_64.AppImage /path/to/caddy
```

The test uses a temporary directory, random loopback ports and test-only credentials. It verifies the production Caddyfile syntax, then modifies a separate copy for HTTP-only loopback integration; it does not request an ACME certificate, access an Apple account or fetch the iOS runtime.

## First VPS acceptance test

1. Run the install command on a fresh Ubuntu 24.04 VPS. Save the secret owner URL and password privately.
2. Check the provider firewall permits TCP 80 and 443; ensure 7380 is not public.
3. Open the HTTPS owner URL; confirm the browser trusts the certificate and prompts for credentials. In another browser try without the Caddy password and without the x86Sim token.
4. Review Apple licensing; only with authorisation, install the runtime with `ios-simulator-install --runtime`. Wait for the first device to boot.
5. Open the iPhone view, lock/unlock it, swipe, pinch, rotate, restart, and verify the home screen.
6. Drop a small development IPA on the running device's row; launch it and capture a PNG screenshot. Test a physical device before relying on device-specific APIs.
7. Reboot the VPS; verify both web services return and the device remains available to start. Caddy renews the public IP certificate automatically.
