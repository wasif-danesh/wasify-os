# tailscale

[Tailscale](https://tailscale.com) and its daemon, on. A node joins the tailnet only when it is
given an auth key: cloud-init runs `tailscale up --auth-key=...` at first boot (phase 2); the key
is never in the image or the repo. Inside the home, everything stays on the LAN.

Images: server.
