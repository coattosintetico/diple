# Diplē (διπλῆ)

Script to sync KOReader highlights (and books) between my jailbroken Kindle and my laptop, over Wi-Fi + SSH.

The name comes from the Greek name of the marginal signs ancient scholars drew in manuscripts to highlight passages ([Diple (textual symbol)](https://en.wikipedia.org/wiki/Diple_(textual_symbol)), [pronunciation](https://forvo.com/word/%CE%B4%CE%B9%CF%80%CE%BB%E1%BF%86/#grc)).

---

## TL;DR: everyday use

1. **Kindle:** close the book you're reading, then in KOReader: cog menu → **Network** → tick **SSH server** (Wi-Fi must be on).
2. **Laptop:** close KOReader, then run:
   ```
   diple -n    # optional: dry run, shows what would change, changes nothing
   diple       # sync
   ```
3. **Kindle:** untick **SSH server** when done (optional).

Rule of thumb: **run `diple` every time you switch devices.**

---

## What it does

KOReader keeps highlights, notes and reading progress in a sidecar folder next to each book:

```
borges_el-aleph.epub
borges_el-aleph.sdr/metadata.epub.lua   <- highlights, notes, progress
```

Syncing the library folder (books + `.sdr` folders) between the two devices is therefore enough to share everything. No conversion or merging.

`diple` does, in order:

1. Checks that the Kindle is reachable over SSH, and warns if the two clocks disagree by more than 60 s.
2. Mounts the Kindle's library on the laptop with **sshfs** (a temporary folder under `$XDG_RUNTIME_DIR`).
3. **Pull:** `rsync` Kindle → laptop, copying only files that are **newer** on the Kindle.
4. **Push:** `rsync` laptop → Kindle, copying only files that are **newer** on the laptop.
5. Unmounts, prints `pulled N file(s), pushed M file(s).`

Both rsync runs happen on the laptop. The Kindle has no rsync; it only needs its SFTP server, which ships with KOReader.

### Behaviour, precisely

| Situation | Result |
|---|---|
| File exists only on one side | Copied to the other side. |
| File exists on both, one is newer (mtime) | **Newer one wins**, overwrites the other. No merging. |
| File exists on both, identical | Nothing happens. |
| File **deleted** on one side | **Not propagated.** It is copied back from the other side on the next sync. |
| File **moved/renamed** on one side | Treated as delete + new file: you end up with **both** names on both devices. |
| Book's metadata edited (e.g. in Calibre) | The `.epub` is newer, so it gets synced. KOReader re-reads metadata on open; the file browser may need long-press → *Book information* → *Refresh cached book information*. |

"Newer wins" works per file, so highlighting the same book on both devices **between two syncs** loses one side's changes. That's why you sync before switching.

### What is synced / excluded

Synced: everything under the two library folders, recursively (books in any format, `.sdr` folders, subfolders).

Excluded (see `RSYNC_OPTS` in `diple`):
- `*.old`: KOReader's own sidecar backups (`metadata.epub.lua.old`). Each device keeps its own.
- `*.sdr/*.mbp*`, `*.mbs`, `*.azw3f/r`, `*.pds/pdt`, `*.yjr/yjf`: files the Kindle's *native* reader also drops into `.sdr` folders.
- `/dictionaries/`, `/*.kual`, `/*.run_hotfix`: Kindle/jailbreak files in `documents/`, not books.
- `*.tmp`, `.DS_Store`; empty folders are skipped too.

Nothing outside the two library folders is touched (KOReader settings, history, etc. are per device).

### Reading the output

```
== Kindle -> laptop
  date only  book              barry-schwartz_por-que-mas-es-menos.epub
  changed    reading progress  epicteto_enquiridion
== laptop -> Kindle
  nothing to copy
```

Each line is one file that is (or, with `-n`, would be) copied in that direction:
- **new**: doesn't exist on the other side yet.
- **changed**: size differs; the contents really changed.
- **date only**: same size, newer timestamp. Almost certainly identical (e.g. the copy tool didn't keep the date); copying just aligns the dates.
- **reading progress**: KOReader's sidecar (`<book>.sdr/metadata.*.lua`: position, highlights, notes) for that book.

Folders whose only difference is their timestamp aren't shown.

---

## Assumptions (and how to change them)

| Assumption | Default | Change it via |
|---|---|---|
| SSH alias for the Kindle | `kindle` (in `~/.ssh/config`) | `DIPLE_HOST` |
| Library on the Kindle | `/mnt/us/documents` | `KINDLE_LIB` |
| Library on the laptop | `~/Documents/epubs` | `LOCAL_LIB` |
| Max tolerated clock difference | 60 s | `MAX_SKEW` |
| KOReader *Book metadata location* | **book folder** (`.sdr` next to the book) on **both** devices | KOReader: cog menu → Document → Book metadata location. The other two options keep sidecars inside KOReader's own folder, which `diple` doesn't sync. |
| Kindle's IP address | `192.168.0.23` | `HostName` in `~/.ssh/config` (see below) |
| Same KOReader version line on both | laptop v2026.07.1, Kindle v2026.07.2 nightly | Update both together. |

To override the defaults, create `~/.config/diple/config` (sourced as bash) with any of:

```bash
LOCAL_LIB="$HOME/books"
KINDLE_LIB="/mnt/us/documents"
DIPLE_HOST="kindle"
MAX_SKEW=60
```

Anything not set keeps the default at the top of `diple`.

---

## Rules for using it safely

- **Close the book** on the device you were reading before syncing (KOReader writes the sidecar on close/suspend), and close KOReader on the laptop.
- **Sync every time you switch devices.** Last writer wins; nothing is merged.
- **Delete on both devices.** On the Kindle: KOReader file browser, long-press → Delete (removes the `.sdr` too). Deleting on one side only means the file comes back.
- **Move/rename on both devices**, and **move the `.sdr` folder with its book** (otherwise KOReader shows the book without highlights). Example, moving a book into `sci-fi/`:
  ```bash
  # laptop
  cd ~/Documents/epubs && mkdir -p sci-fi && mv dan-simmons_la-caida-de-hyperion.* sci-fi/
  # Kindle (from the laptop); or in KOReader: long-press → Cut, then Paste in the folder
  ssh kindle 'cd /mnt/us/documents && mkdir -p sci-fi && mv dan-simmons_la-caida-de-hyperion.* sci-fi/'
  ```
  The `.*` matches both the `.epub` and its `.sdr`. Then `diple -n` should show no file copies.
- **Edit book metadata without renaming the file**, or rename on both sides (as above).

---

## Setup (one time; already done on this laptop)

### Laptop

1. Packages: `sudo apt install sshfs rsync`
2. Install the script, from the repo folder:
   ```bash
   make install     # symlinks ~/.local/bin/diple -> ./diple
   make uninstall   # removes the symlink
   ```
   Because it's a symlink, edits to `diple` in the repo apply immediately; no reinstall needed. `~/.local/bin` must be on `PATH` (it is here). Install elsewhere with `make install PREFIX=/some/dir`.
3. KOReader on the laptop: AppImage in `~/Applications/koreader/`, `latest` symlink → current version, `~/.local/bin/koreader` → `latest`. To update: download the new `koreader-vX-x86_64.AppImage` from the [releases page](https://github.com/koreader/koreader/releases), `chmod +x` it, and repoint `latest`.

### SSH access to the Kindle

Background: SSH is a remote terminal. The Kindle runs the **server** (KOReader's built-in dropbear), the laptop is the **client**. Login uses a **key pair**: the private key stays on the laptop (`~/.ssh/id_ecdsa`), the public key (`~/.ssh/id_ecdsa.pub`) is listed in the Kindle's `authorized_keys`.

1. **Key:** `ssh-keygen -t ecdsa` (KOReader's wiki recommends ecdsa; other types may not be accepted). Already exists: `~/.ssh/id_ecdsa`.
2. **Authorize it on the Kindle:** the public key line goes into `/mnt/us/koreader/settings/SSH/authorized_keys` (one key per line). Already done. To add another key later:
   ```bash
   cat ~/.ssh/NEWKEY.pub | ssh kindle 'cat >> /mnt/us/koreader/settings/SSH/authorized_keys'
   ```
   First time ever, without a working key: in KOReader enable *Login without password (DANGEROUS)*, start the server, log in with user `root` and any password, add the key, then switch back to *Login with key only*.
3. **KOReader SSH menu** (cog menu → Network → SSH server), current settings:
   - *Login with key only (SECURE)*: **on**.
   - *SSH port*: 2222 (KOReader's default, instead of the standard SSH port 22).
   - Optional: *Start SSH server with KOReader* (no need to tick it each time; slightly less secure and more battery), or bind *Toggle SSH server* to a gesture.
4. **Alias on the laptop**, in `~/.ssh/config` (this is what makes `ssh kindle` work):
   ```
   Host kindle
       HostName 192.168.0.23
       User root
       Port 2222
       IdentityFile ~/.ssh/id_ecdsa
   ```
5. **Test:** `ssh kindle 'echo ok'` prints `ok` with no password prompt.

### The Kindle's IP address

The router hands out IPs (DHCP) and the Kindle's may change, e.g. after a router restart or on another network. When `diple` can't connect:
- See the current IP: the popup shown when starting the SSH server, or KOReader cog menu → Network → *Network info*.
- Update `HostName` in `~/.ssh/config`.
- To stop it changing: in the router's admin page (usually `http://192.168.0.1`), look for **DHCP reservation** / static lease and pin the Kindle's MAC address to `192.168.0.23`.

---

## Troubleshooting

| Message | Meaning / fix |
|---|---|
| `cannot reach 'kindle'` | Run `ssh -v kindle` to see the real error: |
| … `Connection refused` | Kindle reachable, SSH server not running → start it in KOReader. |
| … `Connection timed out` / `No route to host` | Wrong IP, Kindle Wi-Fi off/asleep, or not on the same network → check IP (above). |
| … `Permission denied (publickey)` | Key not in the Kindle's `authorized_keys`, or wrong `IdentityFile`. |
| … `REMOTE HOST IDENTIFICATION HAS CHANGED` | The IP now points to another device, or KOReader regenerated its host key. If you're sure it's the Kindle: `ssh-keygen -R '[192.168.0.23]:2222'`, then connect again and answer `yes`. |
| `sshfs is not installed` | `sudo apt install sshfs` |
| `WARNING: Kindle clock is off` | Fix the Kindle's time (KOReader: cog menu → Device → Time and date), otherwise "newer wins" can pick the wrong file. |
| A book shows no highlights | Its `.sdr` folder doesn't match its filename (moved/renamed without the `.sdr`), or *Book metadata location* differs from "book folder". |
| Stale mount after a crash | `fusermount3 -u $XDG_RUNTIME_DIR/diple.*` |

**Backups:** before the first sync, both libraries were saved in `~/.local/share/diple/backup-2026-10-20/` (`laptop-epubs.tar.gz`, `kindle-sdr.tar.gz`). For a fresh backup of the Kindle sidecars:
```bash
ssh kindle 'cd /mnt/us/documents && /mnt/us/koreader/tar -cf - *.sdr' | gzip > kindle-sdr-$(date +%F).tar.gz
```

---

## Repository contents

- `diple`: the script (bash). Defaults at the top; sync options in `RSYNC_OPTS`.
- `Makefile`: `make install` / `make uninstall`.
- `ksync-plan.md`: the original design brief (the script was first called `ksync`). Design decisions that differ from it: sshfs instead of rsync on the Kindle, `-rt` instead of `-a`.
- `koreader-docs/` (git-ignored, not in the repo): local copy of KOReader's user guide, wiki and source, used to verify KOReader details. To recreate it:
  ```bash
  mkdir koreader-docs && cd koreader-docs
  git clone --depth 1 https://github.com/koreader/koreader.git source
  git clone --depth 1 https://github.com/koreader/koreader.wiki.git wiki
  git clone --depth 1 https://github.com/koreader/koreader.github.io.git website
  pandoc -f html -t gfm --wrap=none website/user_guide/en.html -o user-guide-en.md
  ```
