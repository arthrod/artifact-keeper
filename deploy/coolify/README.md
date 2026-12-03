# Artifact Keeper as the runner cache (Coolify)

This instance is a pull-through cache for the gharp runners
(`arthrod/actions-runner-pool`, branch `deploy`). It holds no
artifacts of its own: every repository is a public remote.

| Key | Upstream | Client URL (from runners) |
| --- | --- | --- |
| `dockerhub` | registry-1.docker.io | host dockerd mirror `http://127.0.0.1:5050` |
| `ghcr` | ghcr.io | `127.0.0.1:5050/ghcr/<owner>/<image>:<tag>` |
| `npm-remote` | registry.npmjs.org | `http://artifact-keeper:8080/npm/npm-remote/` |
| `pypi-remote` | pypi.org | `http://artifact-keeper:8080/pypi/pypi-remote/simple/` |
| `crates-remote` | index.crates.io | `sparse+http://artifact-keeper:8080/cargo/crates-remote/` |
| `go-remote` | proxy.golang.org | `http://artifact-keeper:8080/go/go-remote` |
| `github-releases` | github.com | `http://artifact-keeper:8080/general/github-releases/<owner>/<repo>/releases/download/<tag>/<asset>` |

The `bootstrap` service (inline in the compose file; `bootstrap.sh` and `repos.json` here are readable copies) creates them on every deploy (idempotent;
it never deletes) and caps each at `PROXY_CACHE_CAP_BYTES` (LRU eviction).

## One-time host setup

```bash
# 1. Network shared by Artifact Keeper and the runner containers.
docker network create ci-cache

# 2. Cargo source replacement, mounted read-only at /.cargo in each runner.
sudo mkdir -p /data/gharp/cargo
sudo tee /data/gharp/cargo/config.toml >/dev/null <<'EOF'
[source.crates-io]
replace-with = "artifact-keeper"

[source.artifact-keeper]
registry = "sparse+http://artifact-keeper:8080/cargo/crates-remote/"
EOF

# 3. After Artifact Keeper is deployed and healthy: make the host Docker
#    daemon use it as its Docker Hub mirror. Jobs run `docker pull` through
#    the host socket, so this caches them too. registry-mirrors is
#    reloadable: SIGHUP, no container restarts. If the mirror is down,
#    dockerd falls back to Docker Hub.
sudo python3 - <<'EOF'
import json
p = "/etc/docker/daemon.json"
c = json.load(open(p))
c["registry-mirrors"] = ["http://127.0.0.1:5050"]
json.dump(c, open(p, "w"), indent=2)
EOF
sudo systemctl reload docker
docker info --format '{{.RegistryConfig.Mirrors}}'
```

## Coolify

* Build pack: Docker Compose, location `/docker-compose.coolify.yml`, branch `deploy`.
* Domain for service `web`: `https://artifacts.rodrigues.ai:3000` (UI; `:3000` is the container port, not public; Coolify shows it as `https://artifacts.rodrigues.ai`). No extra proxy: Coolify's proxy routes it. Do not put the domain on `backend` without `:8080`.
* Optional domain for service `backend`: `https://registry.rodrigues.ai:8080`, only if packages must be reachable from outside the server.
* Environment: see `.env.coolify.example` (`POSTGRES_PASSWORD`, `JWT_SECRET`, `AK_WEBHOOK_SECRET_KEY`,
  `ADMIN_PASSWORD` are required). Log in to the UI as `admin`.
* The `bootstrap` service exits after it runs; that is expected.
