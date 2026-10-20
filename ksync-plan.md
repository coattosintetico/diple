# ksync — Sync KOReader library + highlights between Kindle and laptop over SSH

## Context for the agent

- The user has a jailbroken Kindle running KOReader, and KOReader on a Linux laptop.
- **Goal:** read the same books on both devices with the same highlights and notes. Optionally the user also highlights on the laptop.
- **Mechanism:** KOReader stores annotations in sidecar folders (`<book>.sdr/metadata.<ext>.lua`) next to each book. Syncing the library folder (books + `.sdr` folders) keeps both devices consistent. No format conversion is needed.
- **Sync is manual:** the user runs one command on the laptop.
- **No merging:** the user guarantees they sync before switching devices. Per file, last writer wins.
- **No USB:** everything goes over Wi-Fi + SSH.
- The user is a technical Linux user, terminal-first. **Keep it simple.** A previous attempt at the SSH setup was confusing, so the priority is a minimal, well-verified path.

**Before doing anything, consult the KOReader documentation the user provides,** especially the SSH server section and the "Book metadata location" setting. Details below marked **(verify)** come from memory and may be wrong or outdated.

---

## How to communicate with the user (important)

The user is an experienced programmer but **not experienced with networking**. For **every** command or action the user has to perform themselves, on the laptop or on the Kindle:

1. **Give the exact command to copy-paste** or the exact menu path to tap. Fill in real values; if you can't, use clearly marked placeholders like `<KINDLE_IP>` and say how to get each one.
2. **Say where to run it:** laptop terminal, Kindle KOReader menu, or a shell on the Kindle via SSH.
3. **Explain what it does** in one or two plain sentences, and what output to expect if it worked.
4. **Explain every networking concept the first time it appears,** briefly and concretely. At minimum:
   - **IP address / local network:** what the Kindle's IP is, why it's needed, and how to find it. In KOReader this is likely under Network info (verify in the manual). Alternatively, look at the router's admin page, or run `ip neigh` or `nmap -sn <subnet>` on the laptop. Explain why it can change (DHCP) and what a DHCP reservation is and how it's usually set on a router.
   - **SSH:** what it is (a remote terminal), plus the client/server roles. The Kindle is the server and the laptop the client.
   - **Port:** what it means, and why KOReader uses 2222 instead of 22.
   - **SSH keys:** the public vs private key, which one goes where, and why it replaces passwords. `authorized_keys` is the list of public keys allowed in.
   - **`~/.ssh/config` aliases:** why `ssh kindle` works after adding one.
   - **Host key fingerprint prompt** on first connection: what it is and that answering "yes" once is expected.
   - **rsync:** what it does, why it must exist on both ends, and what `--update` and dry-run mean.
5. **If a command fails,** explain the likely error messages ("Connection refused", "Connection timed out", "Permission denied (publickey)") and what each means: server not started, wrong IP or not on the same Wi-Fi, key not installed.

Don't batch many user-run steps at once. Give one step, wait for the user's result, then continue.

---

## Phase 0 — Gather facts (ask the user, don't guess)

1. KOReader version on the Kindle and on the laptop. Both should be similar, since the sidecar format changed in 2024.
2. Library path on the Kindle (likely `/mnt/us/books` or similar) and the desired path on the laptop (e.g. `~/books`).
3. Kindle's IP on the home network. Recommend setting a DHCP reservation on the router so it's stable.
4. Confirm *Settings → Document → Book metadata location* is set to the default "book folder" (`.sdr` next to the book) on **both** devices.

---

## Phase 1 — SSH server on the Kindle (make this painless)

**Goal:** `ssh kindle` works from the laptop with a key and no password prompts.

1. **Generate a dedicated key on the laptop** if the user doesn't want to reuse one:
   `ssh-keygen -t ed25519 -f ~/.ssh/kindle -C kindle`
   Check the manual for whether KOReader's SSH server (dropbear) supports ed25519 on this version. If not, use RSA.
2. **Put the public key on the Kindle** in KOReader's authorized keys file. **(verify)** The path is likely `koreader/settings/SSH/authorized_keys`, i.e. `/mnt/us/koreader/settings/SSH/authorized_keys`.
   - Chicken-and-egg: with no USB, the first copy needs password login. KOReader's SSH menu has an option for login without password / a default password. **(verify)** Use it once, `ssh-copy-id` or `cat key.pub | ssh ... 'cat >> path'`, then turn passwordless login off.
3. **Start the server on the Kindle** from the KOReader menu: Tools/Network → SSH server → start. Port is likely **2222**, user `root`. **(verify)**
   - Simplicity win: bind "start SSH server" to a gesture, or check whether the manual offers "start on boot".
4. **Add an alias on the laptop**, in `~/.ssh/config`:
   ```
   Host kindle
       HostName <kindle-ip>
       Port 2222
       User root
       IdentityFile ~/.ssh/kindle
       IdentitiesOnly yes
   ```
5. **Verify:** `ssh kindle 'echo ok; uname -a'` returns without a password prompt.

**Deliverable:** a short, numbered checklist written for the user (`SSH-SETUP.md`, under 15 lines), covering only the steps they repeat, i.e. starting the server, plus the one-time setup.

---

## Phase 2 — Make rsync available on the Kindle

1. Check: `ssh kindle 'which rsync; ls /mnt/us/bin 2>/dev/null'`
2. If `rsync` is missing, obtain a **static ARM (armhf) rsync binary**. Prefer a trustworthy source; ask the user before downloading anything.
   - Copy it to `/mnt/us/bin/rsync` via `scp kindle:` or `cat | ssh`, then `chmod +x`.
   - Verify with `ssh kindle '/mnt/us/bin/rsync --version'`.
3. Fallback if the user rejects adding binaries: implement sync with `tar` over SSH, a full copy each direction. Document that it's slower.

---

## Phase 3 — The `ksync` script (bash, laptop side)

**Behaviour:** pull then push, with `rsync -a --update`, so the newer file wins per file.

```
rsync -a --update [--rsync-path=/mnt/us/bin/rsync] -e ssh kindle:<KINDLE_LIB>/ <LOCAL_LIB>/
rsync -a --update [--rsync-path=/mnt/us/bin/rsync] -e ssh <LOCAL_LIB>/ kindle:<KINDLE_LIB>/
```

**Requirements:**
- Config at the top of the script or in `~/.config/ksync/config`: host alias, both library paths, remote rsync path.
- `-n` / `--dry-run` flag: show what would change in both directions.
- Reachability check first: `ssh -o ConnectTimeout=5 kindle true`. If it fails, print a clear hint ("Is Wi-Fi on and the SSH server started in KOReader?").
- Readable summary output: `--itemize-changes` or `--info=NAME`, plus a count of files changed per direction.
- **No `--delete`.** Deletions are intentionally not propagated, because two-way `--delete` is dangerous. Document this.
- Exclude junk: `.DS_Store`, `*.tmp`, `*.old`. **(verify)** Check the manual for whether KOReader writes backup sidecars that shouldn't sync.
- `set -euo pipefail`, non-zero exit on failure.
- Install to `~/.local/bin/ksync`.

---

## Phase 4 — Test

1. **Dry run:** `ksync -n` and inspect the output.
2. Highlight on the Kindle → close the book → `ksync` → open on the laptop → highlight is present.
3. Highlight on the laptop → close → `ksync` → open on the Kindle → highlight is present.
4. **Clock sanity:** compare `ssh kindle date` with local `date`. `--update` depends on mtimes, so warn if skew exceeds a minute.
5. Confirm a new book added on the laptop appears on the Kindle after sync.

---

## Usage rules to document for the user

- Close the book on both devices before syncing. KOReader writes the sidecar on close/suspend.
- Always run `ksync` before switching devices. No merging exists, so the last writer wins.
- Delete books manually on both sides.
- Keep both KOReader versions roughly in step.
