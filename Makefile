
TAILSCALE ?= /Applications/Tailscale.app/Contents/MacOS/Tailscale
PORT = 8768

tailnet:
	TAILSCALE_BE_CLI=1 "$(TAILSCALE)" serve --bg --https=443 --set-path=/photostory "http://127.0.0.1:$(PORT)"
