# Ryoku key sounds on Windows

- `engine/keysounds.cpp` – the Windows engine (low-level keyboard hook + XAudio2). Build:
  `g++ -O2 -std=c++17 -municode -mwindows -static -o ryoku-keysounds.exe keysounds.cpp -lole32`
- `profiles/` – 11 profiles made with Ryoku's `ryoku-keysounds-import` from the Mechvibes
  bundle (MIT, see `profiles/LICENSE-mechvibes`).
- Shipped to `ryoku/bin/ryoku-keysounds.exe` and `ryoku/share/keysounds/`.
- Own profiles: `%LOCALAPPDATA%\Aether\ryoku\keysounds\<name>\` with 16-bit PCM WAVs named
  `<role>-<n>.wav` (roles: down, up, space, enter, backspace; `-up` variants for release).
- Settings: Aether Settings > Windows settings > Mouse & keyboard > Key sounds. The shell writes
  `%LOCALAPPDATA%\Aether\ryoku\keysounds.conf` and starts/stops the engine (shell/daemons/KeySounds.qml).
