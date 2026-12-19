#!/bin/bash
set -u
export THEOS="${THEOS:-$HOME/theos}"
fail() {
  echo "::error::build failed in $1"
  grep -E 'error:|Error|error ' "$2" | head -20 | while IFS= read -r line; do echo "::error::$line"; done
  tail -40 "$2"
  exit 1
}
# CC module icons (Settings > Control Center listing)
mkdir -p wardherecc/Resources
echo iVBORw0KGgoAAAANSUhEUgAAAB0AAAAdCAYAAABWk2cPAAAAsklEQVR4nO3XwQ3DIAwFUGCEdrFkgjJaO0FYLFkhPSFRyxTbsc0l//gV5cURSBADksd7ObFekiOXCLufQhP7hycPEL4/eYAQTqMHLRK9pmwzZdIbFWd/bb5oBUewGtpCz89qj3JAFZQLqqBckIz2FkbtOSAJ7a1IytYQo+0U2AdwpyShPVgKklEMkIIstIWugGxUAxShGpmDYudSyxy5xHm/12va6iRYWIMhgGtFjfVd5gvHXEw2AYTMqwAAAABJRU5ErkJggg== | base64 -d > wardherecc/Resources/icon.png
echo iVBORw0KGgoAAAANSUhEUgAAADoAAAA6CAYAAADhu0ooAAABgElEQVR4nO3a4ZHCIBAF4BdKuGtMK9DS7irQxrQF/YXD4AaygYVlw/sZo8PnCwTHLGDk5+/04pwvnef1vmw9N3uiNtxacmiXenEUJJAfK/ktjASkQrX71ejoSIA2uNwJoya2JOeopXygltr0CU0uPmAt3na8S9d6FsuXbZjDNDqh1jKh1qIe+rjcqnyOaqhHPi63YrBaKAUrAauFruX3/7zrfSqha63tRQIKobUWnziqoClkSZuAIqgkElAEXUsNJKAEKrH4xOkOlVp84nSFSs/LMFWge1ppiQQqQMP9KPc9VCSQQCE0HnDpfJNCAoVQamA5bIsVlkrxpcvBtlphqVRZjLZge8zLMNVuLylsbyRQ+T7KnbOtkIDAhmHr4FsiAaGdUWvElohtAVPYHl+E6F6XAvVqe/6bZi0Tai0Tai2O8yjoqHle78txGu09gFZxAO9J5tHibS4+YCmh6ViXro+lVmPLV6MWsJQhiRrtl02qpOQcHand3FhZEG0Nc4p4A6V1mlrzRkxvAAAAAElFTkSuQmCC | base64 -d > wardherecc/Resources/icon@2x.png
echo iVBORw0KGgoAAAANSUhEUgAAAFcAAABXCAYAAABxyNlsAAACPElEQVR4nO3d21XDMBCE4bFLgMagAlIaVEAaIy3AU0LiW1byjryS5n82zuHzHgXkk3iAQy+fb78e54nU5XQe9p4j+wQtgq6VC538Qz2hTktFNh/cM+o0K/JoOUiwj1k9Nq+AUJ+3NcWrkytYW1tOi7iCTWvNy7TmqrxmuJravJbcxmcHKHtTPy0LxG64mlqf7h01ucRGQFPr3dVTk0tMuMQGLQm8NLnEhEtMuMSES0y4xIRLTLjEusT9+fgu8jrd4V5hSwB3hTsFZQN3hbsUE7gb3C1EFnAXuBY8BnDzuFa0169399duGvdIWKBx3KNrFvfoqQUaxY0ACzSIGwUWaAw3EizQEG40WKAh3Ig1gRtxaoEGcKPCApXjRoYFCuN6bo5EhwUK4pa8AxClIrjedwBqmFqgAO4aRC5wLbAAGfcZRCpwTbAAEdcK4X1cFFiAiJvyS7b6JkddFryAa5xaoMAb2l7gWmGBQn+K5QLXDAsU/kwEY22NCgsU/vfXGyIyLHDAxk10EM8O2RXzAK7hIh225bgHpwZY4OD93BykWmCBAJvlKVg1wQIBcIH60KyFwAWeA9d4AcLgAuuANcIC+tQ6tVCT21rCJSZcYsIlJlxiwiU2enyrvJp3OZ0HTS4x4RIbAZ8HTqj/rp6aXGI3XE2vT/eOmlxiD7ia3n1N/WaTK+C8lty0LBBbxNX0prXmtTq5Ara15WQC1K2geZbhM625muLHrB56kl9CtCf5TesJudgzKJdqEdpjKfwDLx/li1ZVracAAAAASUVORK5CYII= | base64 -d > wardherecc/Resources/icon@3x.png
for d in wardhereprefs wardherecc wardherehelper; do
  echo "::notice::building $d"
  make -C "$d" clean > "/tmp/$d.log" 2>&1
  if ! make -C "$d" stage FINALPACKAGE=1 THEOS="$THEOS" >> "/tmp/$d.log" 2>&1; then
    fail "$d" "/tmp/$d.log"
  fi
  echo "::notice::$d staged:"
  find "$d/.theos/_" -maxdepth 6 | head -30
done

rm -rf staging packages
mkdir -p staging/var/jb/Library/PreferenceLoader/Preferences packages
for d in wardhereprefs wardherecc wardherehelper; do
  cp -R "$d/.theos/_/"* staging/
done
cp layout/Library/PreferenceLoader/Preferences/WardhereAdBlock.plist \
   staging/var/jb/Library/PreferenceLoader/Preferences/
chmod 4755 staging/var/jb/usr/bin/wardhere-adblock-helper
mkdir -p staging/DEBIAN
cp control staging/DEBIAN/control
echo "::notice::staging tree:"
find staging | head -60

python3 - <<'PY'
import io, os, tarfile, time
def tar_bytes(root, arcroot='.'):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode='w:xz') as tf:
        for dirpath, dirnames, filenames in os.walk(root):
            for name in sorted(dirnames + filenames):
                full = os.path.join(dirpath, name)
                arc = os.path.join(arcroot, os.path.relpath(full, root))
                tf.add(full, arcname=arc, recursive=False)
    return buf.getvalue()
def ar_member(name, data):
    hdr = f"{name:<16}{int(time.time()):<12}{0:<6}{0:<6}{0o100644:<8o}{len(data):<10}`\n".encode()
    return hdr + data + (b'\n' if len(data) % 2 else b'')
os.makedirs('packages', exist_ok=True)
out = 'packages/com.libane25.wardhereadblock_1.3.0_iphoneos-arm64.deb'
with open(out, 'wb') as f:
    f.write(b'!<arch>\n')
    f.write(ar_member('debian-binary', b'2.0\n'))
    # control.tar.gz
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode='w:gz') as tf:
        tf.add('staging/DEBIAN/control', arcname='./control')
    f.write(ar_member('control.tar.gz', buf.getvalue()))
    # data.tar.xz without DEBIAN
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode='w:xz') as tf:
        for dirpath, dirnames, filenames in os.walk('staging'):
            if 'DEBIAN' in dirnames and dirpath == 'staging':
                dirnames.remove('DEBIAN')
            for name in sorted(dirnames + filenames):
                full = os.path.join(dirpath, name)
                arc = os.path.join('.', os.path.relpath(full, 'staging'))
                tf.add(full, arcname=arc, recursive=False)
    f.write(ar_member('data.tar.xz', buf.getvalue()))
print(out, os.path.getsize(out))
PY
ls -lh packages/