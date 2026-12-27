#!/bin/zsh
# Install only on a clean account. Existing credentialed installs need an
# attended migration. --check reports conflicts without modifying the Mac.
set -euo pipefail
cd "${0:A:h}"
umask 077
[[ $EUID != 0 ]] || { print -u2 'Run as your logged-in user, without sudo.'; exit 1; }
[[ $# == 0 || ( $# == 1 && "$1" == --check ) ]] || { print -u2 'Usage: zsh install.sh [--check]'; exit 2; }
app_root="$HOME/Applications"
cli_root="$HOME/.local/bin"
agent_root="$HOME/Library/LaunchAgents"
label=local.mads.MacSessionHelper
name='Mac Session Helper.app'
target="$app_root/$name"
plist="$agent_root/$label.plist"
for directory in "$app_root" "$cli_root" "$agent_root"; do
    [[ ! -L "$directory" ]] || { print -u2 'Refusing a symlinked installation directory.'; exit 1; }
done

conflict=0
for file in "$target" "$app_root/Mac Auto Unlock.app" "$app_root/Sensitive Fields AutoFill.app" \
            "/Applications/$name" "/Applications/Mac Auto Unlock.app" "/Applications/Sensitive Fields AutoFill.app" \
            "$plist" "$cli_root/mac-session"; do
    if [[ -e "$file" || -L "$file" ]]; then
        print "Already present: $file"
        conflict=1
    fi
done
if launchctl print "gui/$EUID/$label" >/dev/null 2>&1; then
    print 'Mac Session Helper is already loaded.'
    conflict=1
fi
if [[ $conflict == 1 ]]; then
    print 'Existing installation preserved. See docs/MIGRATION.md before switching.'
    [[ "${1:-}" == --check ]] && exit 0
    exit 1
fi
if [[ "${1:-}" == --check ]]; then
    print 'No conflicting installation found. No changes made.'
    exit 0
fi

zsh build.sh local
python3 scripts/verify-bundle.py "build/local/$name" local
mkdir -p "$app_root" "$cli_root" "$agent_root"
stage=$(mktemp -d "$app_root/.MacSessionHelper.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto "build/local/$name" "$stage/$name"
codesign --verify --deep --strict "$stage/$name"
/usr/bin/python3 - "$target" "$stage/agent.plist" "$label" <<'PY'
import pathlib,plistlib,sys
app,output,label=sys.argv[1:]
data={'Label':label,'ProgramArguments':[app+'/Contents/MacOS/MacSessionHelper'],
      'LimitLoadToSessionType':'Aqua','RunAtLoad':True,'KeepAlive':{'SuccessfulExit':False},
      'ProcessType':'Interactive','ThrottleInterval':10,'Umask':63,
      'StandardOutPath':'/dev/null','StandardErrorPath':'/dev/null'}
pathlib.Path(output).write_bytes(plistlib.dumps(data))
PY
# No existing app, client, or agent is ever unloaded or replaced.
mv -n "$stage/$name" "$target"
[[ ! -e "$stage/$name" ]] || { print -u2 'Installation target appeared. Stopped.'; exit 1; }
install -m 755 mac-session "$stage/client"
ln "$stage/client" "$cli_root/mac-session"
ln "$stage/agent.plist" "$plist"
launchctl bootstrap "gui/$EUID" "$plist"
print "Installed $target"
print 'Open Mac Session Helper to configure screen unlocking and AutoFill separately.'
