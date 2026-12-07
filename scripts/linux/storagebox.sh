#!/bin/bash
# Hetzner Storage Box in Debian on the tablet: SSH key (the password is asked only once, by ssh-copy-id),
# "storagebox" SSH alias, mounted in ~/StorageBox with sshfs (or rclone remote "storagebox:" without FUSE).
# Usage: bash storagebox.sh <user>      (e.g. u123456; the host is <user>.your-storagebox.de, SSH port 23)
set -e
U=${1:?usage: bash storagebox.sh <storage box user>}
H=$U.your-storagebox.de
echo "== Storage Box $U"
sudo apt-get install -y -q sshfs rclone openssh-client >/dev/null
mkdir -p ~/.ssh && chmod 700 ~/.ssh
[ -f ~/.ssh/storagebox ] || ssh-keygen -q -t ed25519 -f ~/.ssh/storagebox -N "" -C "pad5-debian"
ssh-keyscan -p 23 "$H" 2>/dev/null >> ~/.ssh/known_hosts
grep -q "^Host storagebox$" ~/.ssh/config 2>/dev/null || \
  printf 'Host storagebox\n  HostName %s\n  User %s\n  Port 23\n  IdentityFile ~/.ssh/storagebox\n  ServerAliveInterval 15\n' "$H" "$U" >> ~/.ssh/config
chmod 600 ~/.ssh/config
if ! ssh -o BatchMode=yes storagebox pwd >/dev/null 2>&1; then
  echo "== Type the Storage Box password (only this time):"
  ssh-copy-id -p 23 -s -i ~/.ssh/storagebox.pub "$U@$H"
fi
ssh -o BatchMode=yes storagebox pwd >/dev/null || { echo "!! Key login failed"; exit 1; }
rclone config create storagebox sftp host "$H" user "$U" port 23 key_file ~/.ssh/storagebox >/dev/null
mkdir -p ~/StorageBox
if mountpoint -q ~/StorageBox || sshfs storagebox: ~/StorageBox -o reconnect,ServerAliveInterval=15 2>/tmp/sshfs.err; then
  echo "== Done: the Storage Box is in ~/StorageBox"
  grep -q "gbos storagebox" ~/.bashrc || \
    echo '[ -e /dev/fuse ] || sudo mknod -m 666 /dev/fuse c 10 229; mountpoint -q ~/StorageBox || sshfs storagebox: ~/StorageBox -o reconnect,ServerAliveInterval=15 2>/dev/null  # gbos storagebox' >> ~/.bashrc
else
  echo "== sshfs not available here ($(head -1 /tmp/sshfs.err)). Use rclone:"
  echo "   rclone ls storagebox:            rclone copy storagebox:folder ~/Download/folder -P"
fi
