# keepassxc-cli for ci_scripts/run_kdbx_compatibility_gate.sh on a Mac without
# KeePassXC installed. Built on first use by ./keepassxc-cli.
FROM alpine:3
RUN apk add --no-cache keepassxc
ENV QT_QPA_PLATFORM=offscreen
ENTRYPOINT ["keepassxc-cli"]
