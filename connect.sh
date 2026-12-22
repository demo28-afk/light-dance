#!/usr/bin/env bash
#
# grant-macbook-access.sh
#
# Run ONCE on the Mac mini you want to reach. It will:
#   0) show THIS machine's name / chip / RAM / IP and ask you to confirm
#   1) authorize the MacBook's SSH key on this mini account
#   2) enable Remote Login (sshd) on this mini
#   3) add the alias `m6-mini` to the MacBook's ~/.ssh/config
#      (so on the MacBook you just run:  ssh m6-mini)
#
# The MacBook's login password is asked ONCE (needed so the mini can write
# the alias into the MacBook's ~/.ssh/config).
#
# Run on the mini:
#   bash <(curl -fsSL https://raw.githubusercontent.com/<you>/<repo>/main/grant-macbook-access.sh)
#
set -euo pipefail

MB_USER="roboticlab2"
MB_HOST="192.168.5.62"
MB_PUBKEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOLM/RNcZh6ulxt6EweAhSiMd6a/3aPZb4Lo65f2ZJpk mac-to-jbot'
MB_KEY="~/.ssh/id_ed25519_jbot"
ALIAS="m6-mini"

say()  { printf '\033[1;34m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }

MINI_USER="$(whoami)"
COMPUTER_NAME="$(scutil --get ComputerName 2>/dev/null || hostname)"
LOCAL_HOST="$(scutil --get LocalHostName 2>/dev/null || hostname -s)"
MODEL_ID="$(sysctl -n hw.model 2>/dev/null || echo '?')"

HW="$(system_profiler SPHardwareDataType 2>/dev/null || true)"
CHIP="$(printf '%s\n' "$HW" | awk -F': ' '/Chip:/ {print $2; exit}')"
MEMORY="$(printf '%s\n' "$HW" | awk -F': ' '/Memory:/ {print $2; exit}')"
[ -n "${CHIP:-}" ]   || CHIP="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo '?')"
[ -n "${MEMORY:-}" ] || MEMORY="$(awk '/MemTotal/ {printf "%.0f GB", $2/1048576}' /proc/meminfo 2>/dev/null || echo '?')"

MINI_IP="$(ifconfig 2>/dev/null | awk '/inet 192\.168\.2\.[0-9]+/ {print $2; exit}')"
[ -n "${MINI_IP:-}" ] || MINI_IP="$(ipconfig getifaddr en0 2>/dev/null || true)"
[ -n "${MINI_IP:-}" ] || MINI_IP="$(ipconfig getifaddr en1 2>/dev/null || true)"
[ -n "${MINI_IP:-}" ] || MINI_IP="<unknown>"

echo
say "This machine:"
echo "    Name      : ${COMPUTER_NAME}"
echo "    Hostname  : ${LOCAL_HOST}.local"
echo "    Model     : ${MODEL_ID}"
echo "    Chip      : ${CHIP}"
echo "    Memory    : ${MEMORY}"
echo "    IP        : ${MINI_IP}"
echo "    Account   : ${MINI_USER}"
echo
printf 'Is this the Mac mini you want to grant access to? [y/N] '
read -r ans
case "${ans:-}" in
  [yY]|[yY][eE][sS]) ;;
  *) warn "Aborted — nothing changed."; exit 1 ;;
esac

# 1) Authorize the MacBook's key for this mini account ----------------------
say "Authorizing MacBook key for account '${MINI_USER}' ..."
mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
touch "$HOME/.ssh/authorized_keys"; chmod 600 "$HOME/.ssh/authorized_keys"
if grep -qF "$MB_PUBKEY" "$HOME/.ssh/authorized_keys"; then
  say "Key already authorized."
else
  printf '%s\n' "$MB_PUBKEY" >> "$HOME/.ssh/authorized_keys"
  say "Key added to ~/.ssh/authorized_keys."
fi

# 2) Ensure Remote Login (sshd) is on ---------------------------------------
if netstat -an 2>/dev/null | grep -qE '\.22[[:space:]].*LISTEN'; then
  say "Remote Login already enabled."
else
  say "Enabling Remote Login (sudo may prompt) ..."
  if ! sudo systemsetup -setremotelogin on; then
    warn "Could not enable Remote Login automatically."
    warn "Enable manually: System Settings > General > Sharing > Remote Login."
  fi
fi

# 3) Write the `m6-mini` alias into the MacBook's ~/.ssh/config ------------
MINI_HOST="${LOCAL_HOST}.local"
say "Registering alias '${ALIAS}' on the MacBook (${MB_USER}@${MB_HOST}) ..."
MINI_KEY="$HOME/.ssh/id_ed25519"
[ -f "$MINI_KEY" ] || ssh-keygen -t ed25519 -N '' -q -f "$MINI_KEY"

if ! ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
       "${MB_USER}@${MB_HOST}" true 2>/dev/null; then
  say "Installing this mini's key on the MacBook — the MacBook password is asked ONCE."
  if ! ssh-copy-id -o StrictHostKeyChecking=accept-new -i "${MINI_KEY}.pub" "${MB_USER}@${MB_HOST}"; then
    warn "Could not auto-configure the MacBook. Add this block to ~/.ssh/config on the MacBook manually:"
    echo
    echo "Host ${ALIAS}"
    echo "    HostName ${MINI_HOST}"
    echo "    User ${MINI_USER}"
    echo "    IdentityFile ${MB_KEY}"
    echo "    IdentitiesOnly yes"
    echo "    StrictHostKeyChecking accept-new"
    echo
    exit 0
  fi
fi

if ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new "${MB_USER}@${MB_HOST}" \
     "grep -q 'Host ${ALIAS}' ~/.ssh/config 2>/dev/null"; then
  say "Alias '${ALIAS}' already present on the MacBook."
else
  ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new "${MB_USER}@${MB_HOST}" \
    "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/config && chmod 600 ~/.ssh/config" <<EOF

Host ${ALIAS}
    HostName ${MINI_HOST}
    User ${MINI_USER}
    IdentityFile ${MB_KEY}
    IdentitiesOnly yes
    StrictHostKeyChecking accept-new
    ConnectTimeout 5
EOF
  say "Alias '${ALIAS}' added to the MacBook's ~/.ssh/config."
fi

echo
say "Done. From the MacBook, just run:  ssh ${ALIAS}"
echo "  -> ${MINI_USER}@${MINI_HOST} (current IP ${MINI_IP})"
