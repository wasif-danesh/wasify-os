# tailscale

[Tailscale](https://tailscale.com) and its daemon, on. A machine joins the tailnet only when it is
given an auth key, never in the image or the repo. Only the edge VM joins (`just edge`,
docs/plan.md D16); the k3s nodes have the daemon but stay off the tailnet.

Images: server.
