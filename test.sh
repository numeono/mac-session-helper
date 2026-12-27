#!/bin/zsh
set -eu
umask 077
cd "${0:A:h}"
/usr/bin/python3 Tests/desktop_status.py
mkdir -p build
swiftc Sources/Policy.swift Sources/StateFiles.swift Tests/StateFiles/main.swift -o build/state-tests
build/state-tests
swiftc Shared/SessionState.swift Sources/Policy.swift Tests/main.swift -o build/policy-tests
build/policy-tests
swiftc Sources/Policy.swift Sources/Protocol.swift Tests/Protocol/main.swift -o build/protocol-tests
build/protocol-tests
swiftc Sources/MainRunLoop.swift Tests/ModalRunLoop/main.swift -o build/modal-tests
build/modal-tests
swiftc Sources/TrustedLoginwindow.swift Tests/TrustedLoginwindow/main.swift -o build/trust-tests -framework AppKit -framework Security
build/trust-tests
if [[ "${1:-}" == "--live-display" ]]; then
    swiftc Sources/Policy.swift Sources/MainRunLoop.swift Sources/DisplayWake.swift Tests/DisplayWakeRunLoop/main.swift -o build/display-wake-appkit-test -framework AppKit -framework IOKit
    build/display-wake-appkit-test
fi

swiftc Sources/UpdatePolicy.swift Tests/UpdatePolicy/main.swift -o build/update-policy
build/update-policy
swiftc -typecheck -suppress-warnings Shared/*.swift Sources/*.swift
swiftc -typecheck -suppress-warnings -D MAC_AUTOFILL Shared/*.swift AutoFill/*.swift
swiftc -D UI_TESTS Shared/{SessionMark,HelperPanel,SecureEntry,HelperDialog}.swift Tests/Snapshot.swift Sources/Overview.swift AutoFill/SetupView.swift Tests/AutoFill/AutoFillSetup.swift -o build/setup-test
build/setup-test
if [[ "${1:-}" == --integration ]]; then
    swiftc -suppress-warnings -D MAC_AUTOFILL Shared/Vault.swift Shared/SessionState.swift AutoFill/Prompt.swift Tests/AutoFill/MacAutoFill.swift -o build/autofill-test
    codesign --force --sign - --options runtime build/autofill-test
    build/autofill-test
    python3 Tests/Vault/run.py
    python3 Tests/Companion/run.py
    dep=$(scripts/prepare-sparkle.sh)
    swiftc -typecheck -suppress-warnings -D SIGNED_UPDATES -F "$dep" -framework Sparkle Shared/*.swift Sources/*.swift
    python3 Tests/Updater/run.py
fi
