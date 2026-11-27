# Copy to distribution/config.local.sh (untracked) and fill in, or export the
# same variables in the environment. deploy.sh and build-ota.sh refuse to run
# without them.

# rsync target of the over-the-air install folder: an SSH host alias from
# ~/.ssh/config, a colon, and the server folder (must end in /).
NEXTPASS_OTA_DEST="ssh-alias:/var/www/example.com/nextpass/"
# The public URL of that folder (no trailing slash).
NEXTPASS_OTA_BASE_URL="https://example.com/nextpass"
# Apple Developer team ID used to sign the Ad Hoc export.
NEXTPASS_TEAM_ID="YOURTEAMID"
