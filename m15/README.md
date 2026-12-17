# M15 · Compose, multi-container apps and Quadlet

You describe the whole stack in one file and start it with one command. Then you hand the same stack to systemd, which starts it at boot and brings it back after a crash.

> **Ticket LB-115** · from: the application developers
>
> "Starting five containers by hand in the right order is not a deployment."
>
> **Done when:** the whole stack comes up with one command, from one file (Exercise 1), and as a systemd service that returns after a crash (Exercise 3).

**Time:** about 85 minutes (Exercise 1: 25 min, Exercise 2: 15 min, Exercise 3: 30 min, break-fix: 15 min). This is the second capstone of the course.

**You need:** `lab start m15` provides the portal image and the database password.

## Before you start

```bash
lab update
lab start m15
cd ~/lab/work/m15
```

## Exercise 1: One file for the whole stack

**1.1 Read it.**

```bash
cat compose.yaml
cat web/portal.conf
```

| In Modules 13 and 14 | In the file |
|---|---|
| `podman network create` | nothing: every stack gets its own network |
| `--name db` | the service's name, also its name in the network |
| `-v bank-data:/...` | `volumes:`, in the service and at the end of the file |
| `-p 8088:8080` | `ports:`, only for the web server |
| `until pg_isready ...` | `healthcheck` and `depends_on: condition: service_healthy` |

**1.2 The password stays outside.** Compose reads a file called `.env` and fills in `${...}`:

```bash
install -m 600 ~/.config/lab/portal-db.env .env
cut -d= -f1 .env
ls -l .env | awk '{print $1}'
```

**Expected:** `PORTAL_DB_PASSWORD` and `-rw-------`. `compose.yaml` goes into Git, `.env` never does.

**1.3 Start.**

```bash
time podman-compose up -d
until curl -sf http://localhost:8088/portal/health/ready; do sleep 0.5; done
podman-compose ps --format '{{.Names}} {{.Status}}'
curl -s http://localhost:8088/portal/api/info | jq -c '[.environment, .database]'
```

**Expected:** some seconds, `ready`, three containers `bank_db_1`, `bank_portal_1` and `bank_web_1`, and `["production","pool"]`. Look at your browser too: the portal is at `http://localhost:8088/` on the VM.

**1.4 Who waited for whom?**

```bash
podman inspect -f '{{.Name}} {{.State.StartedAt}}' bank_db_1 bank_portal_1 bank_web_1 | cut -c1-40
podman-compose logs portal 2> /dev/null | grep '^portal:'
```

**Expected:** the portal started a few seconds after the database, not together with it: it waited until the database was **healthy**.

**Why it matters:** `depends_on` alone waits only for the start. A database that has started isn't a database that answers.

## Exercise 2: Live with it

**2.1 Change something.** Change the file, then run the same command again:

```bash
sed -i 's/PORTAL_DB_POOL: "10"/PORTAL_DB_POOL: "20"/' compose.yaml
podman-compose up -d > /dev/null 2>&1
until curl -sf http://localhost:8088/portal/health/ready; do sleep 0.5; done
podman exec bank_portal_1 printenv PORTAL_DB_POOL
podman exec bank_db_1 psql -U portal -tAc 'SELECT count(*) FROM accounts'
```

**Expected:** `ready`, `20` and `3`. The containers are new, the data is the old one. Nobody logs in to change a running container: the file is the truth.

**2.2 Stop and remove. What is left?**

```bash
podman-compose down > /dev/null 2>&1
podman ps --filter name=bank_ --format '{{.Names}}' | wc -l
podman volume ls -q | grep '^bank_'
```

**Expected:** `0` containers, and the volume `bank_data` is still there. `podman-compose down -v` would delete it as well. On a production server, `-v` is the most expensive letter of the day.

**2.3 A crash.**

```bash
podman-compose up -d > /dev/null 2>&1
until curl -sf http://localhost:8088/portal/health/ready; do sleep 0.5; done
podman kill bank_portal_1 > /dev/null
podman ps -a --filter name=bank_portal_1 --format '{{.Status}}'
curl -s -o /dev/null -w '%{http_code} after %{time_total} s\n' http://localhost:8088/portal/health/ready
podman-compose down -v > /dev/null 2>&1
```

**Expected:** `Exited (137) ...`, and an error (`504` or `502`) after about 3 seconds. Without `proxy_connect_timeout 3s` in `web/portal.conf`, nginx lets the customer wait a whole minute for a container that no longer exists.

Nobody started the portal again. Compose starts a stack, but it doesn't stay to look after it. That is the next exercise.

## Exercise 3: The same stack as systemd services

systemd already looks after Tomcat on your servers (Module 1). **Quadlet** teaches it containers: you write a small file, and systemd makes a service from it.

**3.1 Read the four files.**

```bash
ls quadlet
cat quadlet/bank-portal.container
```

| Line | Meaning |
|---|---|
| `Network=bank.network` | the network from the file next door |
| `Requires=`, `After=` | the database first |
| `Secret=` | the Podman secret, not a file with a password |
| `Notify=healthy` | "started" means healthy, not only running |
| `Restart=always` | bring it back |
| `WantedBy=default.target` | start it at boot |

**3.2 Install and start.**

```bash
mkdir -p ~/.config/containers/systemd
cp quadlet/* ~/.config/containers/systemd/
systemctl --user daemon-reload
systemctl --user start bank-portal
systemctl --user is-active bank-network bank-db bank-portal
curl -s http://localhost:8091/portal/health/ready; echo
```

**Expected:** three times `active`, then `ready`. You started one service; systemd worked out the rest. And `start` came back only when the portal was healthy.

**3.3 The same crash.**

```bash
podman kill bank-portal > /dev/null
until curl -sf http://localhost:8091/portal/health/ready; do sleep 0.5; done
systemctl --user show bank-portal -p NRestarts
```

**Expected:** `ready` again by itself, and `NRestarts=1`.

**3.4 And after a restart of the server?**

```bash
systemctl --user list-dependencies default.target --plain | grep bank
loginctl show-user $USER -p Linger
```

**Expected:** `bank-portal.service`, and `Linger=yes`: your services start at boot, even when you aren't logged in. Without `loginctl enable-linger`, they would end when you log out.

| | Compose | Quadlet |
|---|---|---|
| Written for | developers: start and throw away | servers: always on |
| Looks after it | nobody | systemd |
| Password | `.env` | Podman secret |
| Logs | `podman-compose logs` | `podman logs` |

**The ticket is closed:** one file for the developers, four for the server, and no list of commands in anybody's head.

## Break-fix challenge (15 minutes)

The night shift typed the compose file again from a printout:

```bash
systemctl --user stop bank-portal bank-db
cp broken/compose.yaml compose-night.yaml
podman-compose -f compose-night.yaml up -d > /dev/null 2>&1
./check.sh
```

There are **three** faults, one behind the other. Repair `compose-night.yaml`, then start it again with the same command. Done when `./check.sh` reports no open points.

<details>
<summary>Solution</summary>

1. **The web server has ended, `Permission denied`:** the bind mount of `portal.conf` needs `Z`.
2. **HTTP 000 on port 8088:** `8088:80`, but this nginx listens on 8080.
3. **`Connection to localhost:5432 refused`:** inside the portal's container, `localhost` is the portal itself. The database's name is `db`.

```bash
again() { podman-compose -f compose-night.yaml down > /dev/null 2>&1; podman-compose -f compose-night.yaml up -d > /dev/null 2>&1; ./check.sh; }
sed -i 's#default.conf:ro$#default.conf:ro,Z#' compose-night.yaml; again
sed -i 's/8088:80"/8088:8080"/' compose-night.yaml; again
sed -i 's#//localhost:5432#//db:5432#' compose-night.yaml; again
```

</details>

## Clean up

```bash
podman-compose -f compose-night.yaml down -v > /dev/null 2>&1
systemctl --user stop bank-portal bank-db bank-network bank-data-volume
rm ~/.config/containers/systemd/bank*
systemctl --user daemon-reload
podman volume rm bank-data
podman network rm bank
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Unit bank-portal.service not found` | no `daemon-reload`, or a mistake in the file | `/usr/libexec/podman/quadlet --user --dryrun` shows the mistake |
| `start` hangs, then fails | the container never became healthy | `podman logs bank-portal`, `systemctl --user status bank-portal` |
| `no such secret` | it was removed | `lab start m15` |
| `port is already allocated` | the other stack still runs | `podman ps`, then stop it |

**Next:** Module 16. Information security: "The image scan found 40 vulnerabilities and the container can write anywhere."
