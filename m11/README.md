# M11 · Containerfile best practices

You take an image build that repeats all its work every time and runs as root, and turn it into one that rebuilds in about a second and has no rights it doesn't need.

> **Ticket LB-111** · from: the application developers
>
> "Our image builds take ten minutes and run as root."
>
> **Done when:** a new version of the portal rebuilds only its last step, and the container runs as an ordinary user (Exercises 2 and 3).

**Time:** about 75 minutes (Exercise 1: 15 min, Exercise 2: 20 min, Exercise 3: 15 min, Exercise 4: 10 min, break-fix: 15 min).

**You need:** `lab start m11` puts Tomcat and `portal.war` into `~/lab/work/m11/app`.

## Before you start

```bash
lab update
lab start m11
cd ~/lab/work/m11
ls app
```

## Exercise 1: The build as it is

**1.1 Read the recipe.** A **Containerfile** (Docker calls it Dockerfile; the content is the same) lists the steps from a base image to yours:

```bash
cat app/Containerfile.slow
```

| Instruction | Does |
|---|---|
| `FROM` | starts from this image |
| `COPY`, `ADD` | puts files in. `ADD` also unpacks a local `.tar.gz` |
| `RUN` | runs a command **while building** |
| `CMD` | says what the container runs **later** |

**1.2 Build it, and build it again.**

```bash
cd app
time podman build -t localhost/portal-slow -f Containerfile.slow . | grep -E '^STEP|Using cache'
time podman build -t localhost/portal-slow -f Containerfile.slow . | grep -E '^STEP|Using cache'
```

**Expected:** eight steps. The second time, each one says `Using cache`, and it takes about a second. Podman keeps the result of every step and reuses it, as long as nothing has changed **up to that step**.

**1.3 Now a normal working day:** a new version of the portal.

```bash
../new-war.sh 1.1
time podman build -t localhost/portal-slow -f Containerfile.slow . | grep -E '^STEP|Using cache'
```

**Expected:** no `Using cache` at all. `COPY . /build` is step 2 and copies the whole folder, so any changed file makes everything after it run again. Here it costs four seconds. In the developers' real build, with downloads and packages, it costs ten minutes, twenty times a day.

**1.4 What else is in there?**

```bash
podman run --rm localhost/portal-slow id -u
podman run --rm localhost/portal-slow ls /build
mkdir /tmp/layers && podman save localhost/portal-slow | tar -xf - -C /tmp/layers
for l in /tmp/layers/*.tar; do tar -xOf $l build/deploy-key.txt 2> /dev/null; done
rm -rf /tmp/layers
```

**Expected:** `0` (root), then `ls` finds no `/build`, because the last `RUN` deleted it. And then the text of the key appears all the same: `This stands for a private key...`

**Why it matters:** a layer is never changed again. Deleting a file in a later step only hides it. Everybody who can pull the image can read the key, and the image isn't any smaller.

## Exercise 2: The build as it should be

**2.1 Rare changes first, frequent changes last.**

```bash
cat Containerfile
printf '%s\n' '*.txt' '*.log' 'Containerfile*' > .containerignore
time podman build -t localhost/portal-good . | grep -E '^STEP|Using cache'
```

| Rule | Here |
|---|---|
| What changes rarely comes first | Java, Tomcat, the user; then the WAR |
| Copy what you need, by name | `COPY portal.war`, not `COPY . ` |
| Make and delete in the same step | `mv ... && rm -rf ...` in one `RUN` |
| Keep the rest out | `.containerignore`: these files never reach the build |

**2.2 The same working day again.**

```bash
../new-war.sh 1.2
time podman build -t localhost/portal-good . | grep -E '^STEP|Using cache'
podman images --format '{{.Repository}} {{.Size}}' | grep -E 'portal-(slow|good)'
```

**Expected:** three times `Using cache`, and only the steps from `COPY portal.war` on run again. In our test: 1.4 seconds instead of 4.7. The image is also about 20 MB smaller.

The same order helps when you push: the registry already has the lower layers, so only the WAR travels.

## Exercise 3: Not as root

**3.1 Who is it?**

```bash
podman run -d --name good -p 8090:8080 localhost/portal-good
until curl -sf http://localhost:8090/portal/health/live; do sleep 0.5; done
podman exec good id
podman top good user huser args | cut -c1-60
podman exec good sh -c 'echo x > /etc/passwd' || echo "not allowed"
```

**Expected:** `live`, then `uid=10001(tomcat) gid=0(root)`, and `not allowed`. On the server, the process belongs to a number above 165000 that has no rights anywhere.

You have two walls now: rootless Podman (root inside is `student` outside) and an ordinary user inside. On Kubernetes, the first wall is often missing. Then the second one is all there is, and many clusters refuse images that run as root.

**3.2 Why group 0?** The files belong to group `0`, and the group may do what the owner may (`chmod g=u`). Some platforms, such as OpenShift, start your image with a **random** user number, always in group 0:

```bash
podman run --rm --user 54321:0 localhost/portal-good sh -c 'id -u; touch /opt/tomcat/logs/test && echo "can write logs"'
```

**Expected:** `54321` and `can write logs`.

**3.3 Does it stop politely?**

```bash
time podman stop good
podman inspect -f 'exit code {{.State.ExitCode}}' good
podman rm good
```

**Expected:** well under a second, with exit code `143`: Java received the signal and stopped in order. That works because Tomcat itself is process 1. `CMD ["program", "argument"]`, with brackets, starts the program directly, without a shell in between that might swallow the signal.

## Exercise 4: Buildah, the same by hand

**Buildah** is the tool under `podman build`. Without a Containerfile, each step is a command, so a script can build images too:

```bash
c=$(buildah from localhost/portal-good)
buildah run --user 0 $c -- sh -c 'echo "Ternwick Platform Services" > /opt/tomcat/OWNER' < /dev/null
buildah config --label team=portal $c
buildah commit -q $c localhost/portal-hand
buildah rm $c > /dev/null
podman run --rm localhost/portal-hand cat /opt/tomcat/OWNER
podman image inspect -f '{{.Labels.team}} {{.User}}' localhost/portal-hand
```

**Expected:** `Ternwick Platform Services`, then `portal 10001`. (`< /dev/null` is there because `buildah run` reads the keyboard, and would swallow the lines you paste after it.) Use a Containerfile by default: it can be read, reviewed and kept in Git.

## Break-fix challenge (15 minutes)

A colleague "simplified" the build:

```bash
cp Containerfile ../Containerfile.good
cp ../broken/Containerfile Containerfile
cp ../broken/containerignore .containerignore
../try.sh
```

There are **three** faults. Done when `../try.sh` reports no open points.

<details>
<summary>Solution</summary>

1. **`mv: cannot move ... Permission denied`:** `USER 10001` stands before the steps that need root. Prepare as root, and put `USER` near the end.
2. **`portal.war: no such file`:** the file is there, but `.containerignore` contains `*.war`, so the build never sees it.
3. **It builds, and the container ends at once with exit code 0:** `catalina.sh start` starts Tomcat in the background and returns. Process 1 is finished, so the container is too. `run` stays in the foreground.

```bash
sed -i -e '/^USER 10001$/d' -e 's/^EXPOSE 8080$/USER 10001\nEXPOSE 8080/' -e 's/"start"/"run"/' Containerfile
sed -i '/\.war$/d' .containerignore
../try.sh
```

</details>

## Clean up

```bash
cd ~/lab/work/m11
podman rmi -f localhost/portal-slow localhost/portal-good localhost/portal-hand localhost/portal-try > /dev/null
podman image prune -f > /dev/null
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Every step runs again | something in an early `COPY` changes each time | copy by name, later; `.containerignore` |
| A change doesn't arrive in the image | the old container still runs, or the wrong file was built | new container; look at the `STEP` lines |
| `no such file or directory` at `COPY` | outside the build folder, or in `.containerignore` | the last word of `podman build` is the folder |
| `Permission denied` while building | `USER` comes too early | move it down |
| `Exited (0)` at once | the program went to the background | start it in the foreground |

**Next:** [Module 12](../m12/README.md): one image for the portal, the same everywhere.
