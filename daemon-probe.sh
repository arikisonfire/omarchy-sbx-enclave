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
# the lock's holders are read from /proc/locks three times: before and after
# the PID file, and after the health check. Sbx.daemonPresence() counts a
# daemon as gone only when its folder is not there, or nobody held the lock
# in all three reads and nothing took the connection to its socket.
#
# Output: header lines, then the health reply, the settings file and that
# file's ctimes (its own and, for a symlink, the link's), split by a record
# separator line (\n\x1e\n). The settings file is read after the daemon, and
# its times after its content, so a save or a restart in between makes the
# file look newer than it is, never older. Header:
#   checked  when the check began (seconds since the epoch): a daemon that is
#            not there yet reads the settings file as it is after this
#   dir      ok | none (the folder is not there) | unusable | unknown (no folder given)
#   locks1   PIDs holding the lock; "-" no lock file; "?" /proc/locks unreadable
#   pid      the PID in sandboxd.pid, digits only
#   pidtime  sandboxd.pid's mtime: when the daemon took the lock
#   locks2   as locks1, after the PID file
#   curl     curl's exit code and HTTP status for GET /daemon/health
#   locks3   as locks1, after the health check
# Paths are taken relative to the daemon folder, so a long folder name does
# not run into the limit on socket paths.

d=${1-}
f=${2-}

# The PIDs that hold a lock on sandboxd.lock: /proc/locks names a lock's file
# by device and inode; only the inode is compared, because on btrfs the
# device there is not the one stat reports. Waiting processes ("->") hold
# nothing yet.
holders() {
  local ino a p e rest out='' ok=''
  ino=$(stat -L -c %i -- sandboxd.lock 2>/dev/null) || { printf -- -; return; }
  # fields: number, type (or "->"), kind, mode, pid, major:minor:inode, ...
  { ok=1; while read -r _ a _ _ p e rest; do
      [ "$a" = "->" ] && continue
      [ "${e##*:}" = "$ino" ] && out="$out $p"
    done; } < /proc/locks 2>/dev/null
  [ -n "$ok" ] || { printf '?'; return; }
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
  body=$(setpriv --pdeathsig KILL -- curl -sS --max-time 6 --unix-socket sandboxd.sock \
    -w '\n%{http_code}' http://localhost/daemon/health 2>/dev/null)
  rc=$?
  code=${body##*$'\n'}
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
