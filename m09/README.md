# M9 · Container fundamentals

You start a container, find it again as an ordinary process on the server, see what separates it from the rest, and give it limits.

> **Ticket LB-109** · from: the engagement lead
>
> "The board said containers. Show us what a container really is before we bet on it."
>
> **Done when:** you can show a container's process, its own view of the system, and a limit that holds (Exercises 1 and 3).

**Time:** about 75 minutes (Exercise 1: 20 min, Exercise 2: 20 min, Exercise 3: 20 min, break-fix: 15 min).

**You need:** Podman, which is on your VM. `lab start m09` stops the servers of Days 1 and 2.

## Before you start

```bash
lab update
lab start m09
cd ~/lab/work/m09
BUSYBOX=docker.io/library/busybox
NGINX=docker.io/library/nginx:stable
```

An **image** is a package: a program together with all the files it needs. A **container** is that program, running. One image can run as many containers.

## Exercise 1: A container is a process

**1.1 Start one and look around inside.**

```bash
podman run -d --name first $BUSYBOX sleep 1000
podman exec first ps
podman exec first hostname
podman exec first id -u
```

**Expected** (the long number and the host name differ):

```
a92784ea4d9c5b1f...
PID   USER     TIME  COMMAND
    1 root      0:00 sleep 1000
    2 root      0:00 ps
a92784ea4d9c
0
```

From the inside it looks like a small computer: its own name, its own process list that starts at 1, and you're `root`.

**1.2 Look at the same thing from outside.**

```bash
CPID=$(podman inspect -f '{{.State.Pid}}' first)
ps -o user,pid,args -p $CPID
podman top first user huser pid hpid
uname -r; podman exec first uname -r
```

**Expected:**

```
USER         PID COMMAND
student   515807 sleep 1000
USER        HUSER       PID         HPID
root        1001        1           515807
6.12.0-209.119.7.1.el9uek.x86_64
6.12.0-209.119.7.1.el9uek.x86_64
```

It's the **same process**: number 1 inside, number 515807 on the server. It's `root` inside, and plain `student` (1001) outside. And there's only one kernel. A virtual machine would have its own.

**1.3 What separates it? Namespaces.** The kernel can give a process its own view of something. Each view has a number:

```bash
for ns in pid net mnt uts user; do
  printf '%-5s server %-22s container %s\n' $ns "$(readlink /proc/self/ns/$ns)" "$(readlink /proc/$CPID/ns/$ns)"
done
```

**Expected:** two different numbers on every line.

| Namespace | Its own view of |
|---|---|
| `pid` | processes |
| `net` | network cards and ports |
| `mnt` | files |
| `uts` | host name |
| `user` | user numbers: root inside is `student` outside |

**Why it matters:** a container isn't a small virtual machine. It's a process with blinkers on. That's why it starts in a fraction of a second, and why a hole in the kernel concerns every container on the server.

**1.4 Who is in charge?**

```bash
ps -C dockerd --no-headers | wc -l
ps -o user,args -C conmon | cut -c1-60 | head -n 3
```

**Expected:** `0`, then a small `conmon` process for each container, owned by `student`.

| | Docker Engine | Podman |
|---|---|---|
| Who starts containers | a service, `dockerd`, that usually runs as root | the command itself, as you |
| If that service stops | no new commands, and containers may stop | there's no such service |
| Commands | `docker run ...` | the same: `podman run ...` |
| Images | OCI standard | the same images |

## Exercise 2: The life of a container

**2.1 It lives as long as its process.**

```bash
podman run --name job $BUSYBOX sh -c 'echo "month-end report"; exit 3'
echo "exit code: $?"
podman ps -a --filter name=job --format '{{.Names}}: {{.Status}}'
podman logs job
podman rm job
```

**Expected:** `exit code: 3`, then `job: Exited (3) ...`, and the log is still there. The process ended, so the container ended. Whatever it printed is its log.

**2.2 A web server, and a port.**

```bash
podman run -d --name web -p 8088:80 $NGINX
until curl -sf -o /dev/null http://localhost:8088/; do sleep 0.5; done
curl -s http://localhost:8088/ | grep -o '<title>.*</title>'
```

**Expected:** `<title>Welcome to nginx!</title>`. `-p 8088:80` reads "server : container". nginx listens on port 80 in its own network, and port 8088 of the server leads there.

**2.3 Predict, then try: which change survives?** You change a page inside the running container. Is it still there after a stop and a start? And in a new container?

```bash
podman exec web sh -c 'echo "changed by hand" > /usr/share/nginx/html/index.html'
curl -s http://localhost:8088/
podman stop web > /dev/null; podman start web > /dev/null
until curl -sf http://localhost:8088/; do sleep 0.5; done
podman rm -f web > /dev/null
podman run -d --name web -p 8088:80 $NGINX > /dev/null
until curl -sf -o /dev/null http://localhost:8088/; do sleep 0.5; done
curl -s http://localhost:8088/ | grep -o '<title>.*</title>'
```

**Expected:** `changed by hand` twice, and then `Welcome to nginx!` again. A change belongs to the **container**, not to the image. When the container is removed, the change is gone.

**Why it matters:** never repair a container by hand. Change the image (Module 11) or the configuration, and start a new one. Data that must survive goes on a volume (Module 14).

**2.4 Stopping politely.**

```bash
time podman stop web
time podman stop first
podman inspect -f '{{.State.ExitCode}}' first
```

**Expected:** `web` stops at once. `first` takes **ten seconds**, with a warning about `SIGKILL`, and has exit code `137`.

`podman stop` asks with a signal (`SIGTERM`), waits ten seconds, and then kills. nginx listens for the signal. `sleep` as process 1 ignores it. A database that gets killed instead of stopped has to repair itself at the next start.

| Exit code | Usually means |
|---|---|
| 0 | finished, all well |
| 1 to 125 | the program itself reports an error |
| 126, 127 | the command can't be run, or doesn't exist |
| 137 | killed (128 + signal 9): by `stop` after ten seconds, or for using too much memory |
| 143 | stopped with `SIGTERM` (128 + 15) |

## Exercise 3: Limits

Without limits, one container can take all the memory of the server. **Cgroups** are the kernel's accounts: they count what a group of processes uses, and stop it at a limit.

**3.1 See the limit by hand.**

```bash
podman run --rm --memory 64m --cpus 0.5 $BUSYBOX sh -c 'cat /sys/fs/cgroup/memory.max /sys/fs/cgroup/cpu.max'
```

**Expected:** `67108864` (64 MB in bytes) and `50000 100000`: 50 of every 100 milliseconds, which is half a CPU.

**3.2 Too much memory: killed.**

```bash
podman run --name greedy --memory 64m --memory-swap 64m $BUSYBOX sh -c 'head -c 200m /dev/zero | tail > /dev/null'
echo "exit code: $?"
podman inspect -f 'killed for memory: {{.State.OOMKilled}}' greedy
podman rm greedy > /dev/null
```

**Expected:** `exit code: 137` and `killed for memory: true`. Nothing in the container's own log says why: a killed program can't write anything.

**3.3 Too much CPU: slowed down.**

```bash
COUNT='i=0; while [ $i -lt 3000000 ]; do i=$((i+1)); done'
time podman run --rm $BUSYBOX sh -c "$COUNT"
time podman run --rm --cpus 0.5 $BUSYBOX sh -c "$COUNT"
```

**Expected:** about twice as long with half a CPU (in our test 2.9 and 5.6 seconds). A CPU limit never kills. It makes things slow, and slow is harder to notice.

**3.4 Java reads the limit.**

```bash
heap() { java_out=$(podman run --rm $1 localhost/oracle-jdk:25 java -XX:+PrintFlagsFinal -version 2> /dev/null); echo "${1:-no limit}: $(echo "$java_out" | awk '/ MaxHeapSize /{print $4/1048576}') MB heap"; }
heap ""
heap "--memory=1g"
heap "--memory=512m"
```

**Expected:** about a **quarter** of what it sees: 3882 MB without a limit, `256` with 1 GB, `128` with 512 MB. So a Tomcat in a 512 MB container gets 128 MB of heap unless you say otherwise. In Module 12 you do, with `-XX:MaxRAMPercentage`.

**The ticket is closed:** a container is a process with its own view (namespaces), its own account (cgroups) and its own files (the image).

## Break-fix challenge (15 minutes)

The branch team has moved three jobs into containers. None of them works:

```bash
./broken/start.sh
timeout 15 podman wait report batch > /dev/null
podman ps -a --format '{{.Names}}: {{.Status}}' | grep -E 'branch-web|report|batch'
./check.sh
```

`podman wait` waits until the two jobs have ended, 15 seconds at most.

Find out why, correct `broken/start.sh`, and run it again. Done when `./check.sh` reports no open points. Keep a memory limit on `report`: the server belongs to others too.

Helpful: `podman logs`, `podman inspect -f '{{.State.OOMKilled}}'`, `podman port`.

<details>
<summary>Solution</summary>

1. **`branch-web` runs, and nobody answers.** `-p 8089:8080` leads to port 8080 in the container, but nginx listens on 80. The status `Up` says only that the process exists.
2. **`report` ended with 137.** It needs around 100 MB for its 40 MB of figures, and may use 16. `OOMKilled` is `true`. Its log ends in the middle of the work.
3. **`batch` ended with 127.** The command is spelled `slep`. `podman logs batch` says `not found`.

```bash
sed -i -e 's/8089:8080/8089:80/' -e 's/--memory 16m --memory-swap 16m/--memory 128m --memory-swap 128m/' -e 's/slep/sleep/' broken/start.sh
./broken/start.sh
until podman logs report | grep -q ready; do sleep 0.5; done
./check.sh
```

</details>

## Clean up

```bash
podman rm -f -t 0 first web branch-web report batch
podman ps -a --format '{{.Names}}'
```

Only `portal-db` from Day 2 may be left, if you still have it.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `the container name "web" is already in use` | an older container has that name, perhaps stopped | `podman rm -f web` |
| `address already in use` | another program uses the port on the server | `ss -ltnp`, or take another port |
| `permission denied` for port 80 | ordinary users can't open ports below 1024 | use 8080 or higher on the server side |
| `short-name ... did not resolve` | an image name without its registry | write it in full: `docker.io/library/nginx` |
| Container ends at once, exit code 0 | its main process had nothing to do | give it a command that keeps running |

**Next:** [Module 10](../m10/README.md): the client pays for a disk full of images nobody can name.
