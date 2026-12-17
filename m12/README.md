# M12 · Containerising Tomcat 11 applications

You build two images: the company's Tomcat, and the portal on top of it. Then you run the same portal image as a test system and as production.

> **Ticket LB-112** · from: the engagement lead
>
> "One image for the portal, the same in every environment and for the next client."
>
> **Done when:** one portal image runs with demo data in test and with the bank's database in production, gets its settings from outside, and reports its own health (Exercise 3).

**Time:** about 85 minutes (Exercise 1: 20 min, Exercise 2: 20 min, Exercise 3: 20 min, Exercise 4: 10 min, break-fix: 15 min).

**You need:** `lab start m12` provides `portal.war`, the private registry and the bank's database.

## Before you start

```bash
lab update
lab start m12
cd ~/lab/work/m12
REG=localhost:5001
```

```
 oracle-jdk:25  ──►  base/tomcat:11.0.30  ──►  portal/portal:1.0  ──►  test, production
   Java              Tomcat, user, logging      WAR, driver, settings     the same image
```

## Exercise 1: The company's Tomcat

Everything you learned about Tomcat on Days 1 and 2 goes into one image, once, for every application.

**1.1 Read it.**

```bash
cat base/Containerfile
grep -E 'Connector|Valve|directory' base/server.xml
cat base/logging.properties
```

| On a server (Days 1 and 2) | In the image |
|---|---|
| `useradd tomcat`, a systemd unit | `USER 10001`, `CMD` |
| `examples`, `manager`, `docs` removed | the same |
| shutdown port closed, version hidden | the same |
| `-Xmx512m` | `-XX:MaxRAMPercentage=60`: follows the container's limit |
| log files in `logs/` | everything to the container's output |
| restart after a memory error | `-XX:+ExitOnOutOfMemoryError`, and whoever runs the container restarts it |

**Why no log files?** A container's files go when it goes. Podman, and later Kubernetes, collect what the main process prints.

**1.2 Build and push it.**

```bash
podman build -q -t $REG/base/tomcat:11.0.30 base
podman push -q $REG/base/tomcat:11.0.30
curl -s http://$REG/v2/base/tomcat/tags/list
```

**Expected:** `{"name":"base/tomcat","tags":["11.0.30"]}`. The first push takes about half a minute: Java and Tomcat are packed and sent.

The tag is Tomcat's version. When a security fix comes out, you build `11.0.31`, and every application gets it with its next build.

## Exercise 2: The portal

**2.1 Read the recipe and the start script.**

```bash
cat portal/Containerfile portal/entrypoint.sh
```

| Part | Why |
|---|---|
| `ENV PORTAL_ENV=dev` | a default that you can replace from outside |
| `HEALTHCHECK` | asks the portal itself, every ten seconds |
| `ENTRYPOINT` | a small script that looks at the settings, then starts Tomcat |
| `exec` in the script | Tomcat **replaces** the script and becomes process 1, so it gets the stop signal |

**2.2 Build, push, run.** Podman's own image format has no field for a health check, so you ask for the Docker format:

```bash
podman build -q --format docker -t $REG/portal/portal:1.0 portal
podman push -q $REG/portal/portal:1.0
podman run -d --name portal-dev --memory 512m -p 8090:8080 $REG/portal/portal:1.0
until curl -sf http://localhost:8090/portal/health/ready; do sleep 0.5; done
curl -s http://localhost:8090/portal/api/info | jq -c '[.version, .environment, .database]'
```

**Expected:** `ready (no database configured)`, then `["1.0","dev","none"]`. Without a database address, the portal shows demo data: good enough for a test.

**2.3 What does it say, and how does it feel?**

```bash
podman logs portal-dev 2>&1 | grep -E '^portal:|startup'
podman logs portal-dev 2>&1 | grep '^access' | tail -n 1
until [ "$(podman inspect -f '{{.State.Health.Status}}' portal-dev)" = healthy ]; do sleep 1; done
podman ps --filter name=portal-dev --format '{{.Names}}: {{.Status}}'
```

**Expected:** the script's line, `Server startup in ...`, an access line, and then `portal-dev: Up ... (healthy)`.

**Why it matters:** `Up` means that the process exists. `healthy` means that the portal answers. You saw on Day 2 how different these can be. Kubernetes doesn't read `HEALTHCHECK`; there you give the same address to a *probe* (Module 18).

## Exercise 3: The same image in production

**3.1 A password that isn't in the image, the command or the history.** Podman keeps it as a **secret**:

```bash
sed -n 's/^PORTAL_DB_PASSWORD=//p' ~/.config/lab/portal-db.env | tr -d '\n' | podman secret create portal-db-password - > /dev/null
podman secret ls --format '{{.Name}}'
```

**Expected:** `portal-db-password`.

**3.2 Run it with production's settings.**

```bash
podman run -d --name portal-prod --memory 512m -p 8091:8080 \
  --network pasta:-T,5432 \
  -e PORTAL_ENV=production \
  -e PORTAL_DB_URL=jdbc:postgresql://localhost:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASSWORD \
  $REG/portal/portal:1.0
until curl -sf http://localhost:8091/portal/health/ready; do sleep 0.5; done
curl -s http://localhost:8091/portal/api/info | jq -c '[.version, .environment, .database]'
podman logs portal-prod 2>&1 | grep '^portal:'
```

**Expected:** `["1.0","production","pool"]`, and `portal: environment production, database pool for ...`. With a database address, the start script switches on the connection pool from Module 7.

`--network pasta:-T,5432` lets this container reach port 5432 of the server. Tomorrow, in Module 13, the two get a network of their own, and you won't need it.

**3.3 Prove it: one image, two environments.**

```bash
podman inspect -f '{{.Name}} {{.ImageDigest}}' portal-dev portal-prod
podman exec portal-prod java -XX:MaxRAMPercentage=60 -XX:+PrintFlagsFinal -version 2> /dev/null | awk '/ MaxHeapSize /{print $4/1048576, "MB heap of 512"}'
podman inspect portal-prod | grep -c "$(sed -n 's/^PORTAL_DB_PASSWORD=//p' ~/.config/lab/portal-db.env)"
```

**Expected:** the same digest twice, `308 MB heap of 512`, and `0`: the password doesn't appear in the container's description.

**3.4 What does it report when the database is gone?**

```bash
podman stop portal-db > /dev/null
podman healthcheck run portal-prod < /dev/null; echo "health check: $?"
curl -s -o /dev/null -w 'live %{http_code}\n' http://localhost:8091/portal/health/live
podman start portal-db > /dev/null
until curl -sf http://localhost:8091/portal/health/ready; do sleep 0.5; done
```

**Expected:** `health check: 1`, `live 200`, and `ready` again without a restart of the portal. (`< /dev/null`: this command reads the keyboard too, and would swallow the lines after it.) The portal is alive but can't work: two different questions, and on Day 5 two different probes.

**3.5 Release 1.1.**

```bash
( cd ~/lab/work/app/portal && mvn -o -q package -Drevision=1.1 ) && cp ~/lab/work/app/portal/target/portal.war portal/
podman build -q --format docker -t $REG/portal/portal:1.1 portal
time podman push -q $REG/portal/portal:1.1
podman rm -f portal-dev > /dev/null
podman run -d --name portal-dev --memory 512m -p 8090:8080 $REG/portal/portal:1.1
until curl -sf http://localhost:8090/portal/health/ready; do sleep 0.5; done
for port in 8090 8091; do curl -s http://localhost:$port/portal/api/info | jq -c '[.version, .environment]'; done
```

**Expected:** a push in about a second, then `["1.1","dev"]` and `["1.0","production"]`. Only the layer with the WAR was new. And going back to 1.0 would be the same command with another tag.

**The ticket is closed:** one image, two environments, settings and password from outside, and a container that knows whether it's well.

## Exercise 4: The next client

The insurer has only a web page so far. How much work is it?

```bash
cat insurer/Containerfile
podman build -q -t $REG/insurer/quotes:0.1 insurer
podman run -d --name quotes -p 8092:8080 $REG/insurer/quotes:0.1
until curl -sf http://localhost:8092/; do sleep 0.5; done
podman exec quotes id -u
```

**Expected:** `Quotes: the next client, on the same Tomcat`, and `10001`. Two lines, and the next client gets your non-root, hardened, well-logged Tomcat.

## Break-fix challenge (15 minutes)

The night shift wrote its own start script for production:

```bash
cat broken/run-prod.sh
./broken/run-prod.sh
./check.sh
```

The portal runs, and customers see wrong accounts: it shows demo data. There are **three** faults, one behind the other. Done when `./check.sh` reports no open points.

```bash
podman logs portal-prod 2>&1 | grep '^portal:'
```

<details>
<summary>Solution</summary>

1. **Demo data in production:** the variable is called `PORTAL_DB_URL`, not `..._URI`. Nobody complains about an unknown variable. The portal's first log line tells you: `no database: demo data`.
2. **`Connection to localhost:5432 refused`:** inside the container, `localhost` is the container itself. `--network pasta:-T,5432` is missing.
3. **`no password was provided`** (or `password authentication failed`)**:** the secret arrives as `PORTAL_DB_PASS`, and the portal reads `PORTAL_DB_PASSWORD`.

```bash
sed -i -e 's/PORTAL_DB_URI/PORTAL_DB_URL/' broken/run-prod.sh
./broken/run-prod.sh; ./check.sh
sed -i -e 's/-p 8091:8080/-p 8091:8080 --network pasta:-T,5432/' broken/run-prod.sh
./broken/run-prod.sh; ./check.sh
sed -i -e 's/target=PORTAL_DB_PASS /target=PORTAL_DB_PASSWORD /' broken/run-prod.sh
./broken/run-prod.sh; ./check.sh
```

</details>

## Clean up

```bash
podman rm -f portal-dev portal-prod quotes
podman secret rm portal-db-password
podman image prune -f > /dev/null
```

Keep the registry, the database and your images: tomorrow you run the whole stack with them.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `HEALTHCHECK is not supported for OCI image format` | built without `--format docker` | 2.2 again |
| `(starting)` for a long time | the portal isn't ready | `podman logs portal-dev` |
| `no secret with name or id` | it was removed, or never created | 3.1 again |
| `the container name ... is already in use` | it's still there from an earlier try | `podman rm -f <name>` |
| `manifest unknown` for `base/tomcat` | the base image isn't in the registry | 1.2 again |

**Next:** Day 4. Operations: "The portal image works. Now run the database next to it, and keep the data."
