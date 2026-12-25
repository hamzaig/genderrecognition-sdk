#!/bin/sh
# Builds and signs the Maven Central bundle. Run by java/scripts/bundle.sh inside the Maven image.
# /gpg = the signing key's home (a Docker volume).
set -eu
export GNUPGHOME=/gpg
command -v gpg >/dev/null || { apt-get update -qq >/dev/null && apt-get install -y -qq gnupg zip >/dev/null; }
command -v zip >/dev/null || { apt-get update -qq >/dev/null && apt-get install -y -qq zip >/dev/null; }
chmod 700 /gpg
if ! gpg --list-secret-keys --with-colons 2>/dev/null | grep -q '^sec'; then
  gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key "MoonSys LTD (GenderRecognition SDK releases) <support@genderrecognition.com>" rsa4096 sign 5y
  NEW=1
fi
FPR=$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')
gpg --keyserver hkps://keyserver.ubuntu.com --send-keys "$FPR" || echo "WARNING: could not send the public key to keyserver.ubuntu.com"
cp -r /src /tmp/p && cd /tmp/p && mvn -B -ntp -q clean verify
V=$(sed -n 's:.*<version>\(.*\)</version>.*:\1:p' pom.xml | head -1)
D=/tmp/b/com/genderrecognition/genderrecognition/$V; mkdir -p "$D"
cp target/genderrecognition-$V.jar target/genderrecognition-$V-sources.jar target/genderrecognition-$V-javadoc.jar "$D/"
cp pom.xml "$D/genderrecognition-$V.pom"
cd "$D"
for f in *.jar *.pom; do
  gpg --batch --pinentry-mode loopback --passphrase '' --armor --detach-sign "$f"
  md5sum "$f" | cut -d' ' -f1 > "$f.md5"; sha1sum "$f" | cut -d' ' -f1 > "$f.sha1"
done
cd /tmp/b && rm -f /out/genderrecognition-$V-bundle.zip && zip -q -r /out/genderrecognition-$V-bundle.zip com
echo; echo "Signing key fingerprint: $FPR"; echo "Bundle: genderrecognition-$V-bundle.zip ($(unzip -l /out/genderrecognition-$V-bundle.zip | tail -1 | awk '{print $2}') files)"
