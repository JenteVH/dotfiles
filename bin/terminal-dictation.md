# Terminal dictation

Focus the Codex CLI prompt in Kitty, press **Super+R**, and speak.
Press the same shortcut again to stop recording. A notification appears while
Whisper transcribes locally, then the text is copied and pasted into the terminal.
Review it and press Enter yourself. **Super+Shift+R** cancels recording or transcription.

The shortcuts are configured in both Niri and Hyprland and work with both the
QWERTY and Colemak keybinding sets. Niri reloads configuration changes automatically;
run `hyprctl reload` after changing Hyprland's bindings. The script uses the active
compositor's IPC to check window focus before pasting.

Uses the default PipeWire microphone; check it with `wpctl status` or your audio
settings when switching machines or disconnecting a headset. Audio stays local.
The multilingual `ggml-large-v3-turbo-q5_0.bin` model detects the spoken language.
Whisper uses the backends available in the installed package. Vulkan can accelerate
inference on AMD and NVIDIA GPUs; check `whisper.log` for the selected backend.
The first run after a driver/cache change can be slower.
Recording stops automatically after three minutes. Temporary audio is removed when
the operation ends.

If focus changes to another window while transcribing, the text is only copied;
return to the terminal and press Ctrl+Shift+V. Text is also kept in the private file
`~/.cache/terminal-dictation/last.txt` until the next dictation replaces it.
Pasting replaces the current clipboard contents. No Enter key is generated.

The executable is `~/.local/bin/terminal-dictation`, linked to the script here.
On NixOS, retained dependencies under `~/.local/share/terminal-dictation/deps` take
precedence. Otherwise the script finds `whisper-cli` (or `whisper-cpp`), `wl-copy`,
and `wtype` on PATH. No API key or network service is used during dictation.

## CachyOS / Arch setup

Refresh the package databases and upgrade while installing dependencies, so
package URLs and installed libraries stay in sync:

```sh
sudo pacman -Syu --needed whisper-cpp ggml-vulkan wtype wl-clipboard pipewire libnotify
mkdir -p ~/.local/bin ~/.local/share/whisper-cpp
ln -s ~/Documents/dotfiles/bin/terminal-dictation ~/.local/bin/terminal-dictation
curl -fL --retry 3 \
  -o ~/.local/share/whisper-cpp/ggml-large-v3-turbo-q5_0.bin.part \
  https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
mv ~/.local/share/whisper-cpp/ggml-large-v3-turbo-q5_0.bin{.part,}
terminal-dictation check
```

The model download is approximately 550 MB. `check` verifies executable and model
availability without recording or changing the clipboard. It does not test the
microphone, GPU, or desktop connection.

Current Arch/CachyOS packages provide the Vulkan backend separately in
`ggml-vulkan`; `ggml` alone supplies CPU inference. When using Paru, add `--repo`
to the command above to restrict upgrades to repository packages and avoid also
building unrelated AUR packages such as custom kernels.

Diagnostics:

```sh
terminal-dictation status
terminal-dictation check
terminal-dictation cancel
terminal-dictation transcribe /path/to/16khz-mono.wav
```

Logs are at `~/.cache/terminal-dictation/{record,whisper}.log`.
`DICTATION_LANGUAGE=en` can select English explicitly;
`DICTATION_MODEL=/path/to/model.bin` selects a different Whisper model.
`DICTATION_WHISPER`, `DICTATION_COPY`, and `DICTATION_TYPE` override executable
paths (or command names), including the retained Nix dependencies. To apply
these to the desktop shortcut, set them in Niri's environment block or Hyprland's
`env` settings and restart the session.

To disable the shortcuts, remove the `cfg/dictation.kdl` include from `niri/config.kdl`.
In Hyprland, remove the two bindings in the Terminal dictation section of `hyprland.conf`.
