# REA workflow for the Joule investigation

Added October 19, 2026, after the owner identified `/Users/steveb/software/rea` as an available tool source.

## Inspected local checkout

- Revision: `1c2c2f1e78a74cdf5e4909ab8e775b090998a51f`.
- Read: repository `AGENTS.md`, `README.md`, Android and firmware guides, and `.agents/skills/reverse-engineer-anything/SKILL.md` with its connection/recovery reference.
- No `rea` executable resolved on this shell's PATH; the checkout had neither `node_modules` nor `dist` when inspected.
- Shell Node: `v22.22.1`, within the package's declared supported range. Repository `.nvmrc` pins `24.18.0`; use the repository's selected toolchain for a source build.
- No REA analysis has run. These are shell/source observations, not REA Evidence records. No MCP registration, provider installation, or user configuration was changed.

## Where it fits

| Artifact / question | REA route | Prerequisite and limit |
|---|---|---|
| Breville APK: find Turbo transport and pairing code | `inspect-android-package`, focused class searches, method inspection, incoming-reference tracing | Existing full JDK 17+ and the verified `jadx-headless-mcp` engine described in the local Android guide. APK authentication is a separate check. |
| Extracted JavaScript bundle | `analyze-javascript-application` | No native decompiler required. First establish that the actual app contains JavaScript relevant to control. |
| Native `.so`, Mach-O, or executable firmware component | Native analysis through Ghidra/Hopper/IDA | Existing configured provider, supported architecture/container, and any necessary load metadata. |
| Firmware container | Region inspection and extraction | This checkout's firmware workflow requires Linux, Binwalk/Unblob and `prlimit`. It is not a ready-to-run Mac route. |
| Recorded BLE/network packets | Selected packet fields and capture inspection | The detailed packet workflow documents Linux prerequisites. Use Mac PacketLogger/Wireshark directly where appropriate; REA does not acquire the iPhone trace. |

REA gives us a focused way to follow an APK method into its serializer and BLE write call, retaining provenance and unknowns. It does not establish that a static code path executes on the Turbo, or that an accepted Bluetooth write starts a cook. The hardware tests remain necessary.

## First substantive REA session

1. Obtain the actual `com.breville.cookingapp` APK and splits, recording version, hashes, and signing identity as described in [the acquisition procedure](REVERSE_ENGINEERING.md).
2. Use the existing local checkout or a pinned REA distribution once runnable; keep analysis outputs in this project's ignored `private-analysis/` directory. CLI use avoids needing an MCP registration change solely to inspect an artifact.
3. Start with package inspection. Focus class searches on Turbo-specific service registration, proximity/authentication, message serialization, and program control.
4. Inspect selected methods and trace their callers. Record class identity, overload selection, artifact hash, REA Evidence IDs, and any decompiler truncation/unknowns.
5. Compare the recovered Turbo sequence with the existing Python library and an actual official-app Bluetooth trace. Resolve `ff08` versus `ff0b`, address fields, outer framing, and key authorization before implementing the Swift transport.

Documented CLI examples, to use **after** the runtime/provider and real APK are available:

```sh
rea inspect-android-package /absolute/path/to/Breville.apk
rea search-android-classes /absolute/path/to/Breville.apk Turbo
rea inspect-android-class /absolute/path/to/Breville.apk fully.qualified.DiscoveredClass
rea inspect-android-method /absolute/path/to/Breville.apk fully.qualified.DiscoveredClass discoveredMethod
rea trace-android-references /absolute/path/to/Breville.apk fully.qualified.DiscoveredClass --method-name discoveredMethod
```

The class and method names above are placeholders, not discoveries. Follow the actual installed command help and tool schemas. Prefer focused queries and saved complete Evidence over dumping the entire decompiled app into chat.

## Current next inputs

REA availability adds a useful analysis path; it does not change the immediate evidence gap. We still need a genuine Breville app artifact for decompilation and the actual cooker's GATT/session evidence for compatibility. No account creation is needed to begin static analysis or Bluetooth inventory.
