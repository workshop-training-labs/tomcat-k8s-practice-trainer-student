# M16 · Container security and image optimisation

You find out where the vulnerabilities come from, build an image without them, and start it so that a break-in has little to work with.

> **Ticket LB-116** · from: Information security
>
> "The image scan found 40 vulnerabilities and the container can write anywhere."
>
> **Done when:** the portal's image has no high or critical vulnerability (Exercise 2), and its container is read-only and has no special rights (Exercise 3).

**Time:** about 75 minutes (Exercise 1: 15 min, Exercise 2: 20 min, Exercise 3: 25 min, break-fix: 15 min).

**You need:** `lab start m16` provides the database on the network `bank`, the portal's source with Maven, and the scanner's databases.

## Before you start

```bash
lab update
lab start m16
cd ~/lab/work/m16
REG=localhost:5001
```

## Exercise 1: What the scanner found

**1.1 The developers' image.** It builds the portal and runs it, all in one:

```bash
cat image/Containerfile.single
podman build -q -f image/Containerfile.single -t $REG/portal/portal:single image
podman images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | grep portal:single
```

**Expected:** about 830 MB.

**1.2 Scan it.** Trivy compares everything in the image with lists of known vulnerabilities:

```bash
cat scan.sh
./scan.sh $REG/portal/portal:single
```

**Expected:** about 50, some of them `CRITICAL`. Your number may differ a little: new vulnerabilities become known every day, in images that haven't changed.

**1.3 Where are they?**

```bash
trivy image --quiet --skip-db-update --skip-java-db-update --offline-scan --scanners vuln --severity HIGH,CRITICAL --format json $REG/portal/portal:single > single.json
jq -r '.Results[]?.Vulnerabilities[]? | .PkgPath | split("/")[0:2] | join("/")' single.json | sort | uniq -c
jq -r '.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL") | .PkgName + " " + .InstalledVersion' single.json | sort -u
podman run --rm --entrypoint sh $REG/portal/portal:single -c 'ls /root/.m2/repository | wc -l; ls /src'
```

**Expected:** every one of them is in Maven's folders: libraries that Maven needs to **build** the portal. The portal itself uses none of them. And the source code is in the image too, for everybody who can pull it.

**Why it matters:** the best way to repair a vulnerability is often to leave the program out. What isn't there needs no patch, and can't be used by an attacker.

## Exercise 2: Build in one image, run in another

**2.1 Two stages.**

```bash
cat image/Containerfile
```

| Line | Why |
|---|---|
| `FROM ... AS build` | the first stage: Maven, the JDK, the source |
| `jlink ...` | makes a small Java with only the parts that a server needs |
| second `FROM` | starts again from an almost empty Oracle Linux |
| `COPY --from=build` | takes only the results |
| `jar -xf` | unpacks the application now: a read-only container can't do it later |

The first stage is thrown away. Only the last one becomes the image.

**2.2 Build, compare, scan.**

```bash
podman build -q --format docker -t $REG/portal/portal:1.0-slim image
podman images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | grep 'portal/portal'
./scan.sh $REG/portal/portal:1.0-slim
```

**Expected:** about 220 MB instead of 830, and `total 0`.

**2.3 What an attacker would find.**

```bash
podman run --rm --entrypoint sh $REG/portal/portal:1.0-slim -c 'for p in mvn javac git gcc; do command -v $p || echo "no $p"; done; ls /src; id -u'
```

**Expected:** four times `no ...`, no `/src`, and user `10001`.

**2.4 A gate for the build server.** With `--exit-code`, the scan stops a release by itself:

```bash
gate() { trivy image --quiet --skip-db-update --skip-java-db-update --offline-scan --scanners vuln --severity HIGH,CRITICAL --exit-code 1 "$1" > /dev/null && echo "release" || echo "stop"; }
gate $REG/portal/portal:single
gate $REG/portal/portal:1.0-slim
podman push -q $REG/portal/portal:1.0-slim > /dev/null && echo "pushed"
```

**Expected:** `stop`, `release`, `pushed`.

**In production,** let the scanner fetch its lists every day (leave out the `--skip` options; here they keep the results the same for the whole class), and scan again what already runs: today's clean image gets its first finding next month.

## Exercise 3: A container that can't do much

**3.1 What a break-in could do today.**

```bash
podman run -d --name soft --network bank $REG/portal/portal:1.0 > /dev/null
podman exec soft sh -c 'echo evil > /opt/tomcat/webapps/evil.jsp && echo "a new page is online"'
podman exec soft grep NoNewPrivs /proc/1/status
podman rm -f -t 2 soft > /dev/null
```

**Expected:** `a new page is online`. Tomcat's user may write where Tomcat reads its applications. That's how web servers get taken over.

**3.2 Lock it.**

```bash
podman run -d --name portal --network bank --memory 512m -p 8091:8080 \
  --read-only --tmpfs /opt/tomcat/temp --tmpfs /opt/tomcat/work --tmpfs /opt/tomcat/conf/Catalina/localhost \
  --cap-drop all --security-opt no-new-privileges --pids-limit 200 \
  -e PORTAL_ENV=production -e PORTAL_DB_URL=jdbc:postgresql://db:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASSWORD \
  $REG/portal/portal:1.0-slim
until curl -sf http://localhost:8091/portal/health/ready; do sleep 0.5; done
```

**Expected:** `ready`. It works as before.

| Option | What it takes away |
|---|---|
| `--read-only` | changing any file of the image |
| `--tmpfs ...` | gives back the three places where Tomcat must write, in memory |
| `--cap-drop all` | root's special rights, such as changing owners or networks |
| `no-new-privileges` | becoming root later, for example with `sudo` |
| `--pids-limit` | starting processes without end |

**3.3 Try the break-in again.**

```bash
podman exec portal sh -c 'echo evil > /opt/tomcat/webapps/evil.jsp'
podman exec portal grep -E 'CapEff|NoNewPrivs' /proc/1/status
podman inspect portal | jq -c '.[0] | {readonly: .HostConfig.ReadonlyRootfs, capabilities: .EffectiveCaps, pids: .HostConfig.PidsLimit}'
```

**Expected:** `Read-only file system`, `CapEff: 0000000000000000`, and `NoNewPrivs: 1`.

**3.4 How do you find the places that need `--tmpfs`?** Ask Podman what a container has changed:

```bash
podman run -d --name probe --network bank -e PORTAL_DB_URL=jdbc:postgresql://db:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASSWORD $REG/portal/portal:1.0-slim > /dev/null
until podman exec probe curl -sf http://localhost:8080/portal/health/ready; do sleep 0.5; done
podman diff probe | grep '^A' | head
podman rm -f -t 2 probe > /dev/null
```

**Expected:** a short list, for example `A /opt/tomcat/conf/Catalina/localhost/portal.xml` and files in `work`. These are the places.

**The ticket is closed:** nothing high or critical in the image, and nowhere to write.

## Break-fix challenge (15 minutes)

Somebody hardened the portal, then changed things until it "almost" worked:

```bash
podman rm -f -t 2 portal > /dev/null
cat broken/run-portal.sh
./broken/run-portal.sh
./check.sh
```

There are **three** faults. Done when `./check.sh` reports no open points.

<details>
<summary>Solution</summary>

1. **`cp: cannot create regular file ... Read-only file system`:** the start script writes `portal.xml`. `--tmpfs /opt/tomcat/conf/Catalina/localhost` is missing.
2. **`--privileged`:** the opposite of hardening: all rights at once. Replace it with `--cap-drop all --security-opt no-new-privileges`.
3. **The image `portal:single`:** use `portal:1.0-slim`.

```bash
sed -i 's#--tmpfs /opt/tomcat/work #--tmpfs /opt/tomcat/work --tmpfs /opt/tomcat/conf/Catalina/localhost #' broken/run-portal.sh
./broken/run-portal.sh; ./check.sh
sed -i 's/--privileged/--cap-drop all --security-opt no-new-privileges/' broken/run-portal.sh
./broken/run-portal.sh; ./check.sh
sed -i 's/portal:single/portal:1.0-slim/' broken/run-portal.sh
./broken/run-portal.sh; ./check.sh
```

</details>

## Clean up

```bash
podman rm -f -t 5 portal db
podman volume rm bank-data
podman network rm bank
podman rmi $REG/portal/portal:single > /dev/null
podman image prune -f > /dev/null
podman images --format '{{.Repository}}:{{.Tag}}' | grep 'portal/portal'
```

**Expected:** `portal:1.0-slim` and `portal:1.0` stay. Tomorrow the slim one goes to Kubernetes.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `failed to download vulnerability DB` | you left out `--skip-db-update` and the network is slow | use `./scan.sh` |
| `first run cannot skip downloading Java DB` | the database isn't on the VM | `lab start m16` |
| the container ends at once with `Read-only file system` | a place to write is missing | `podman logs portal`, then one more `--tmpfs` |
| `HEALTHCHECK is not supported for OCI image format` | built without `--format docker` | 2.2 again |

**Next:** Day 5. The engagement lead: "The cluster is up. Friday 16:00 is go-live."
