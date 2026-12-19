#!/bin/bash
set -u
export THEOS="${THEOS:-$HOME/theos}"
fail() {
  echo "::error::build failed in $1"
  grep -E 'error:|Error|error ' "$2" | head -20 | while IFS= read -r line; do echo "::error::$line"; done
  tail -40 "$2"
  exit 1
}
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
out = 'packages/com.libane25.wardhereadblock_1.2.0_iphoneos-arm64.deb'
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