# LuVideo Studio 2.1.0 — Update Center
Author: Lucas Pham

## Changes
- Startup version checks in the background: LuVideo, yt-dlp, FFmpeg/FFprobe, PowerShell, Deno and Node.js LTS.
- Update banner, detailed comparison, official release links and update log.
- User-confirmed public GitHub Releases channel, proposed tam-pham-duc/LuVideo-Studio. No repository is created or published by this build.
- Optional self-update with stable release metadata, matching asset names, size, SHA-256 digest, x64 PE and version check. Reject downgrade. The helper waits for old processes, replaces on the same volume, backs up old EXE and relaunches when possible.
- Official yt-dlp self-update with backup; optional auto update while idle. Other tool updates are notifications and official links.
- Preserves v2 download queue, history and preferences. Never interrupts active downloads for automatic updates.
- EXE is unsigned; hash checking is not Authenticode. Windows run-time update testing is still needed.

## Build/rebuild
Source is portable PowerShell/WPF plus native Windows launcher C and a Linux GCC/binutils PE builder. No Internet required to build.
```sh
python3 build/build_exe.py
```
Emits executable in parent folder, actual build metadata inside. For future release version changes update version strings in build/build_exe.py (PE version, manifest, file name), MainWindow.xaml, About.xaml, Updates.ps1 (User-Agent), and docs. Linux mock test:
```sh
python3 build/build_exe.py
sed '/^\.section \.idata/,$d' build/payload.S > build/payload-test.S
printf '\n.section .note.GNU-stack,"",@progbits\n' >> build/payload-test.S
gcc -c build/payload-test.S -o build/payload-test.o
gcc -fshort-wchar -O2 build/test_launcher.c build/launcher.o build/payload-test.o -o build/launcher-test
build/launcher-test
build/launcher-test --demo
```
The Windows x64 executable extracts its twelve embedded files to a unique temporary directory, runs the installed PowerShell 7 with process-only execution policy, and cleans up when that child exits. No installation or elevation. Update Center checks official sources at startup; automatic yt-dlp and application updates are opt-in. Not independently tested on Windows in this environment.
