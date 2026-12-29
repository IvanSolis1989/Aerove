part of 'mitm_trust.dart';

// Only changes an absent anchor or one holding the exact same certificate.
const _previewAnchorScript = r'''
set -e
name=flclash-preview-mitm-ca.crt
if [ -d /etc/pki/ca-trust/source/anchors ] && command -v update-ca-trust >/dev/null; then
  anchor=/etc/pki/ca-trust/source/anchors/$name
  set -- "$1" "$2" update-ca-trust extract
elif [ -d /etc/ca-certificates/trust-source/anchors ] && command -v update-ca-trust >/dev/null; then
  anchor=/etc/ca-certificates/trust-source/anchors/$name
  set -- "$1" "$2" update-ca-trust extract
elif [ -d /etc/pki/trust/anchors ] && command -v update-ca-certificates >/dev/null; then
  anchor=/etc/pki/trust/anchors/$name
  set -- "$1" "$2" update-ca-certificates
elif [ -d /usr/local/share/ca-certificates ] && command -v update-ca-certificates >/dev/null; then
  anchor=/usr/local/share/ca-certificates/$name
  set -- "$1" "$2" update-ca-certificates
else
  echo "no supported trust store" >&2
  exit 3
fi
if [ -L "$anchor" ] || { [ -e "$anchor" ] && ! cmp -s "$2" "$anchor"; }; then
  echo "preview anchor belongs to a different certificate" >&2
  exit 4
fi
case "$1" in
  install) install -m 0644 "$2" "$anchor" ;;
  remove) [ -e "$anchor" ] || exit 0; rm -f "$anchor" ;;
  *) exit 2 ;;
esac
shift 2
"$@"
''';
