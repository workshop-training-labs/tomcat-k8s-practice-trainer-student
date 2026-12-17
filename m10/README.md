# M10 · Images, layers and registries

You look inside an image, find out why a disk fills up, run a private registry, and give images names that can be trusted.

> **Ticket LB-110** · from: the account manager
>
> "The client pays for disk full of old images nobody can name."
>
> **Done when:** the team's images are in a private registry with clear names, and the nameless ones are gone (Exercises 2 and 4).

**Time:** about 70 minutes (Exercise 1: 15 min, Exercise 2: 15 min, Exercise 3: 15 min, Exercise 4: 10 min, break-fix: 15 min).

**You need:** Podman. `lab start m10` clears what earlier tries left.

## Before you start

```bash
lab update
lab start m10
cd ~/lab/work/m10
NGINX=docker.io/library/nginx:stable
REG=localhost:5001
```

## Exercise 1: What an image is made of

**1.1 A full name has four parts.**

```
docker.io / library/nginx : stable
registry    repository      tag
```

Leave out the tag, and it's `latest`, which is only a word and doesn't mean "newest". The fourth part is the **digest**, `@sha256:...`: a checksum of the content. A tag can be moved to another image. A digest can't.

```bash
podman images --format 'table {{.Repository}} {{.Tag}} {{.Size}}' | head -n 8
podman image inspect -f '{{.Digest}}' $NGINX
```

**1.2 Layers.** An image is a pile of **layers**. Each one holds the files that one build step added:

```bash
podman image inspect -f '{{len .RootFS.Layers}} layers' $NGINX
podman history --format '{{.Size}}  {{.CreatedBy}}' $NGINX | cut -c1-80 | grep -v '^0B'
```

**Expected:** `7 layers`, and a list with the sizes. Nearly everything is in two of them: the operating system and nginx itself.

**1.3 Build the branch team's notice, and see what is shared.**

```bash
cat notice/Containerfile
podman build -q -t $REG/branch/notice:1.0 notice
podman image inspect -f '{{len .RootFS.Layers}} layers' $REG/branch/notice:1.0
podman images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | grep -E 'nginx:stable|notice'
```

**Expected:** `8 layers`: the seven of nginx and a tiny one with the page. Both images show about 174 MB, but the seven layers are on the disk only **once**.

**1.4 Where the nameless images come from.** Build version 1.0 again with another text, without a new tag, as the team always did:

```bash
for hour in 15 14 13; do
  echo "<h1>Branch notice 1.0: open until $hour:00</h1>" > notice/index.html
  podman build -q -t $REG/branch/notice:1.0 notice > /dev/null
done
podman images --filter dangling=true --format '{{.Repository}} {{.Tag}} {{.ID}} {{.Size}}'
```

**Expected:** three lines with `<none> <none>`. A name can point to only one image. The new build took the name away from the old one, and the old one stayed on the disk without a name. After a year of builds, that's the client's disk.

## Exercise 2: A private registry

**2.1 Start it.** A registry is a web server for images, and it runs as a container too:

```bash
podman run -d --name registry -p 127.0.0.1:5001:5000 -v registry-data:/var/lib/registry docker.io/library/registry:2
until curl -sf -o /dev/null http://$REG/v2/; do sleep 0.5; done
podman push $REG/branch/notice:1.0 2>&1 | tail -n 1
```

**Expected:** an error: `http: server gave HTTP response to HTTPS client`. Podman insists on HTTPS, and it's right. For this one address on your own VM, you allow an exception:

```bash
mkdir -p ~/.config/containers/registries.conf.d
cat > ~/.config/containers/registries.conf.d/lab.conf <<'CONF'
[[registry]]
location = "localhost:5001"
insecure = true
CONF
```

In production the registry gets a certificate (Module 4) and asks for a login (`podman login`).

**2.2 Push with names that mean something.**

```bash
echo '<h1>Branch notice 1.1: open until 17:00</h1>' > notice/index.html
podman build -q -t $REG/branch/notice:1.1 notice > /dev/null
podman push -q $REG/branch/notice:1.0
podman push -q $REG/branch/notice:1.1
curl -s http://$REG/v2/_catalog
curl -s http://$REG/v2/branch/notice/tags/list
```

**Expected:** `{"repositories":["branch/notice"]}` and the tags `1.0` and `1.1`.

**2.3 Run it from the registry,** as another server would. First remove the local copy:

```bash
podman rmi $REG/branch/notice:1.0 > /dev/null
cat run-notice.sh
./run-notice.sh
```

**Expected:** `<h1>Branch notice 1.0: open until 13:00</h1>`. The lines `Copying blob` are its layers, fetched from the registry.

**2.4 Write the digest down.**

```bash
skopeo inspect docker://$REG/branch/notice:1.0 | jq -r .Digest | tee digest-1.0.txt
```

**Expected:** `sha256:` and 64 characters. Keep this file: you need it in the break-fix.

| Name your image by | Good for |
|---|---|
| version, `1.1` | people, releases. Never push different content under the same version |
| Git commit, `1.1-3f9c2ab` | finding the source code |
| digest, `@sha256:...` | production: exactly this content, for ever |
| `latest` | trying something out; never production |

## Exercise 3: Move images without running them

**3.1 skopeo** reads and copies images in registries, without a download to the local storage:

```bash
skopeo list-tags docker://$REG/branch/notice | jq -c .Tags
skopeo copy docker://$REG/branch/notice:1.1 docker://$REG/release/notice:1.1 2>&1 | tail -n 1
curl -s http://$REG/v2/_catalog
```

**Expected:** both tags, then two repositories: `branch/notice` and `release/notice`. This is how a tested image moves to production: the **same** image, not a new build.

**3.2 A server without a network** gets its images as a file:

```bash
podman save -q -o notice-1.1.tar $REG/branch/notice:1.1
ls -lh notice-1.1.tar
tar -tf notice-1.1.tar | head -n 4
podman rmi $REG/branch/notice:1.1 > /dev/null
podman load -q -i notice-1.1.tar
```

**Expected:** a file of about 167 MB, with one entry per layer and a `manifest.json`, then `Loaded image: localhost:5001/branch/notice:1.1`. An image is just an archive.

## Exercise 4: Give the disk back

**4.1 Measure, clean, measure.**

```bash
podman system df
podman images --filter dangling=true -q | wc -l
podman image prune -f
podman images --filter dangling=true -q | wc -l
rm notice-1.1.tar
```

**Expected:** three nameless images, then none.

| Command | Removes |
|---|---|
| `podman image prune` | images without a name that nobody uses |
| `podman image prune -a` | **every** image without a container. On your lab VM: don't, you need them |
| `podman system prune --volumes` | also stopped containers and unused volumes. Volumes hold **data** |

**The ticket is closed.** The team's images have names and versions in one place, and the nameless ones are gone. Put `podman image prune -f` in a timer on every build server.

## Break-fix challenge (15 minutes)

On Friday evening somebody "only tested something":

```bash
./broken/friday.sh
./run-notice.sh
```

There are **three** faults. Done when `./run-notice.sh` shows the notice of version 1.0: `open until 13:00`.

```bash
curl -s http://$REG/v2/_catalog || echo "no answer from the registry"
cat digest-1.0.txt
```

<details>
<summary>Solution</summary>

1. **`connection refused`:** the registry is stopped. `podman ps -a` shows it as `Exited`. `podman start registry` brings it back, with all images, because they are on a volume.
2. **`manifest unknown`:** the script asks for `branch/notices`. The registry answers, and it doesn't know that name.
3. **It runs, and shows `TEST TEST TEST`:** somebody had pushed other content under the tag `1.0`. The tag moved, but the old content is still in the registry, and its digest finds it. Copy it back to the tag:

```bash
podman start registry > /dev/null
until curl -sf -o /dev/null http://$REG/v2/; do sleep 0.5; done
sed -i 's/notices:1.0/notice:1.0/' run-notice.sh
./run-notice.sh
skopeo copy docker://$REG/branch/notice@$(cat digest-1.0.txt) docker://$REG/branch/notice:1.0 2>&1 | tail -n 1
./run-notice.sh
```

A script that runs the image by its digest would never have shown the test page.

</details>

## Clean up

```bash
podman rm -f -t 0 notice
podman rmi -f $REG/branch/notice:1.0 $REG/branch/notice:1.1 > /dev/null
```

Keep the registry running: Modules 11 and 12 use it.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `server gave HTTP response to HTTPS client` | the exception for `localhost:5001` is missing | 2.1: `lab.conf` |
| `connection refused` on port 5001 | the registry isn't running | `podman start registry` |
| `manifest unknown` | no such name or tag in the registry | `_catalog` and `tags/list` |
| `unauthorized` from docker.io | a typo in a public name, or too many downloads | check the name; wait, or sign in |
| `image is in use by a container` | a container, perhaps stopped, still uses it | `podman ps -a`, remove it first |

**Next:** [Module 11](../m11/README.md): image builds that take ten minutes and run as root.
