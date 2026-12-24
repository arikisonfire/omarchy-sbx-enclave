#!/bin/bash
# The poll's reads, in one process (SbxService runs this every few seconds):
#
#   daemon-probe.sh <daemon folder> <sbx settings file>
#
# It runs no sbx and asks the daemon for nothing but GET /daemon/health, the
# one request the daemon does not report to Docker. It tells sbxEnclave
# whether a daemon runs, which one, and what sbx's settings file says.
#
# sbx 0.57's daemon holds an exclusive lock (flock) on sandboxd.lock for as
# long as it runs; the kernel lets go of it when the process ends, also when
# the process is killed. Right after taking the lock, the daemon writes its
# PID to sandboxd.pid, then reads its settings, then opens sandboxd.sock. So
# the lock's holders are read from /proc three times: before and after the
# PID file, and after the health check. Sbx.daemonPresence() counts a daemon
# as gone only when its folder is not there, or nobody held the lock in all
# three reads and nothing took the connection to its socket.
#
# Output: header lines, then the health reply, the settings file and that
# file's ctimes (its own and, for a symlink, the link's), split by a record
# separator line (\n\x1e\n). The settings file is read after the daemon, and
# its times after its content, so a save or a restart in between makes the
# file look newer than it is, never older. Header:
#   checked  when the check began (seconds since the epoch): a daemon that is
#            not there yet reads the settings file as it is after this
#   dir      ok | none (the folder is not there) | unusable | unknown (no folder given)
#   locks1   PIDs holding the lock; "-" no lock file; "?" could not be read
#   pid      the PID in sandboxd.pid, digits only
#   pidtime  sandboxd.pid's mtime: when the daemon took the lock
#   locks2   as locks1, after the PID file
#   curl     curl's exit code and HTTP status for GET /daemon/health
#   locks3   as locks1, after the health check
# Paths are taken relative to the daemon folder, so a long folder name does
# not run into the limit on socket paths.

d=${1-}
f=${2-}

# The PIDs that hold a lock on sandboxd.lock. /proc names a lock's file by
# device and inode; only the inode is compared, because on btrfs the device
# there is not the one stat reports.
holders() {
  local ino pid='' rows rc a p e rest out=''
  ino=$(stat -L -c %i -- sandboxd.lock 2>/dev/null) || { printf -- -; return; }
  # First the process the PID file names: /proc lists the locks it holds with
  # its open files, whatever other programs do with theirs meanwhile.
  { IFS= read -r -n 32 pid < sandboxd.pid; } 2>/dev/null
  pid=${pid//[^0-9]/}
  if [ -n "$pid" ] && [ -d "/proc/$pid/fdinfo" ] \
      && grep -qsE "^lock:.*:$ino " "/proc/$pid/fdinfo/"*; then
    printf ' %s' "$pid"
    return
  fi
  # Then the list of all locks, for a daemon that has not written its PID yet
  # or another process. grep reads it in large parts: bash's `read` seeks back
  # after every line, the kernel then makes the list anew, and a lock that any
  # program let go of in between hides the line behind it.
  rows=$(grep -F ":$ino " /proc/locks 2>/dev/null); rc=$?
  [ "$rc" -le 1 ] || { printf '?'; return; }
  # fields: number, type, kind, mode, pid, major:minor:inode, ...; one that
  # waits ("->" in place of the type) holds nothing yet
  while read -r _ a _ _ p e rest; do
    [ "$a" != "->" ] && [ "${e##*:}" = "$ino" ] && out="$out $p"
  done <<< "$rows"
  [ -n "$out" ] || [ "$rc" = 1 ] || out='?'
  printf '%s' "$out"
}

# bash 5 has the time built in; its decimal sign follows the locale
t0=${EPOCHREALTIME-}
[ -n "$t0" ] || t0=$(date +%s.%N 2>/dev/null)
t0=${t0/,/.}

dir=none l1='?' pid='' pt='' l2='?' rc=- code=- l3='?' body=''
if [ -z "$d" ]; then
  dir=unknown
elif cd -- "$d" 2>/dev/null; then
  dir=ok
else
  # Not there, or not readable? "none" only when the nearest folder above
  # that exists can be entered, so the missing part is really missing.
  x=$d
  while :; do
    if [ -e "$x" ] || [ -L "$x" ]; then dir=unusable; break; fi
    p=${x%/*}; [ -n "$p" ] || p=/
    if (cd -- "$p") 2>/dev/null; then dir=none; break; fi
    if [ "$p" = "$x" ]; then dir=unusable; break; fi
    x=$p
  done
fi

if [ "$dir" = ok ]; then
  l1=$(holders)
  pid=$(head -c 32 -- sandboxd.pid 2>/dev/null | tr -cd 0-9)
  pt=$(stat -L -c %.9Y -- sandboxd.pid 2>/dev/null)
  l2=$(holders)
  # at most 64 KiB of the reply; more is no health reply (curl then fails).
  # -q: a .curlrc must not change what comes back
  body=$(set -o pipefail; setpriv --pdeathsig KILL -- curl -q -sS --max-time 6 --unix-socket sandboxd.sock \
    -w '\n%{http_code}' http://localhost/daemon/health 2>/dev/null | head -c 65536)
  rc=$?
  code=${body##*$'\n'}; [[ $code =~ ^[0-9]{3}$ ]] || code=-
  body=${body%$'\n'*}
  body=${body//$'\x1e'/}
  l3=$(holders)
fi

printf 'checked=%s\ndir=%s\nlocks1=%s\npid=%s\npidtime=%s\nlocks2=%s\ncurl=%s %s\nlocks3=%s' \
  "$t0" "$dir" "$l1" "$pid" "$pt" "$l2" "$rc" "$code" "$l3"
printf '\n\x1e\n%s\n\x1e\n' "$body"
{ [ -n "$f" ] && [ -f "$f" ] && head -c 65536 -- "$f"; } 2>/dev/null
printf '\n\x1e\n'
if [ -n "$f" ]; then
  stat -L -c %.9Z -- "$f" 2>/dev/null
  stat -c %.9Z -- "$f" 2>/dev/null
fi
true
