# M14 · Storage and data persistence

You put the database's files on a volume that outlives every container, back them up, and prove that the backup works.

> **Ticket LB-114** · from: the DBA lead
>
> "If the database container goes, the data goes with it. Unacceptable."
>
> **Done when:** the data is on a named volume, backed up, and restored from that backup (Exercises 1 and 2).

**Time:** about 70 minutes (Exercise 1: 15 min, Exercise 2: 20 min, Exercise 3: 20 min, break-fix: 15 min).

**You need:** `lab start m14` provides the network `bank` and the database password.

## Before you start

```bash
lab update
lab start m14
cd ~/lab/work/m14
PG=docker.io/library/postgres:16
ready() { until podman exec db pg_isready -q -h 127.0.0.1 -U portal; do sleep 0.5; done; echo "database ready"; }
sql() { podman exec db psql -U portal -qtA -c "$1"; }
```

`ready` and `sql` are two small helpers for this terminal. If you open a new one, paste them again.

## Exercise 1: Where the data goes

**1.1 As in Module 13.** A database without any word about storage, and something worth keeping:

```bash
podman run -d --name db --network bank -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD $PG
ready
sql "CREATE TABLE proof (note text); INSERT INTO proof VALUES ('kept')"
sql "SELECT note FROM proof"
podman inspect db | jq -r '.[0].Mounts[] | .Type + " " + .Name[0:12] + " " + .Destination'
```

**Expected:** `kept`, and a volume with a long random name on `/var/lib/postgresql/data`. The image asked for a volume, you didn't name it, so Podman invented a name.

**1.2 Replace the container.**

```bash
podman rm -f -t 5 db > /dev/null
podman run -d --name db --network bank -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD $PG > /dev/null
ready
sql "SELECT note FROM proof"
podman rm -f -t 5 db > /dev/null
```

**Expected:** `relation "proof" does not exist`. The new container got a new, empty volume. This is the ticket.

**1.3 A volume with a name.**

```bash
podman volume create bank-data
podman run -d --name db --network bank -v bank-data:/var/lib/postgresql/data -v ./init:/docker-entrypoint-initdb.d:ro,Z \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD $PG > /dev/null
ready
sql "CREATE TABLE proof (note text); INSERT INTO proof VALUES ('kept')"
podman rm -f -t 10 db > /dev/null
podman run -d --name db --network bank -v bank-data:/var/lib/postgresql/data \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD $PG > /dev/null
ready
sql "SELECT note FROM proof"
sql "SELECT count(*) FROM accounts"
```

**Expected:** `kept` and `3`, from a brand-new container. The second start was faster too: the image found a database and left it alone, including its password and its tables.

**Why it matters:** the container is replaceable, the volume isn't. When you change `POSTGRES_PASSWORD` later, nothing happens: it counts only for an empty volume.

## Exercise 2: Backup and restore

A volume protects against a lost container. It doesn't protect against a lost disk, or a wrong `DELETE`.

**2.1 A dump, while the database runs.**

```bash
podman exec db pg_dump -U portal -Fc portal > portal.dump
ls -lh portal.dump | awk '{print $5}'
sql "DROP TABLE transactions, accounts"
sql "SELECT count(*) FROM accounts"
```

**Expected:** a small file, then `relation "accounts" does not exist`. Somebody had a bad morning.

**2.2 Restore it.**

```bash
podman exec -i db pg_restore -U portal -d portal --clean --if-exists < portal.dump
sql "SELECT count(*) FROM accounts"
```

**Expected:** `3`.

**2.3 The whole volume, with the database stopped.** For a move to another server:

```bash
podman stop -t 30 db > /dev/null
podman volume export bank-data -o bank-data.tar
ls -lh bank-data.tar | awk '{print $5}'
podman volume create bank-copy > /dev/null
podman volume import bank-copy bank-data.tar
podman rm db > /dev/null
podman run -d --name db --network bank -v bank-copy:/var/lib/postgresql/data \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD $PG > /dev/null
ready
sql "SELECT note FROM proof"
```

**Expected:** about 50 MB, then `kept`, now from the copy.

| | `pg_dump` | `podman volume export` |
|---|---|---|
| The database | keeps running | **must be stopped**: files copied while it writes don't fit together |
| Goes into | also a newer PostgreSQL | only the same major version |
| Size | the data | all files |

**2.4 Back to the bank's own volume.**

```bash
podman rm -f -t 10 db > /dev/null
podman volume rm bank-copy
podman run -d --name db --network bank -v bank-data:/var/lib/postgresql/data \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD $PG > /dev/null
ready
```

**The ticket is closed:** a named volume, a backup, and a restore that you have seen working. A backup that nobody ever restored is only a hope.

## Exercise 3: Folders of the server

A **bind mount** shows a folder of the server inside the container. Good for configuration, and full of small traps.

**3.1 Trap one: SELinux.**

```bash
BB=docker.io/library/busybox
mkdir -p uploads && echo "statement" > uploads/a.txt
podman run --rm -v ./uploads:/data $BB cat /data/a.txt
podman run --rm -v ./uploads:/data:Z $BB cat /data/a.txt
ls -Zd uploads | awk '{print $1}'
```

**Expected:** `Permission denied`, then `statement`. The file rights were fine. SELinux lets containers touch only what is labelled for them; `:Z` sets that label, for this one container (`:z` for several). Never use it on `/home` or `/etc`: the label changes for the whole server.

**3.2 Trap two: whose file is it?**

```bash
podman run --rm -v ./uploads:/data:Z $BB touch /data/by-root
podman run --rm --user 10001 -v ./uploads:/data:Z $BB touch /data/by-tomcat
podman run --rm --user 10001 -v ./uploads:/data:Z,U $BB touch /data/by-tomcat
ls -ln uploads
```

**Expected:** the second command fails with `Permission denied`; with `U` it works. Then look at the owners: no longer you (1001), but a number such as `175536`. That is user 10001 of the container, seen from outside (Module 11).

**3.3 Get your files back.** You can't delete what isn't yours, but inside Podman's user namespace you can:

```bash
podman unshare chown -R 0:0 uploads
ls -ln uploads | tail -n 1
rm -r uploads && echo "gone"
```

**Expected:** owner 1001 again, and `gone`.

**3.4 Read-only, and only in memory.**

```bash
podman run --rm -v ./init:/data:ro,Z $BB touch /data/x
podman run --rm --tmpfs /scratch:size=10m $BB df -h /scratch
```

**Expected:** `Read-only file system`, and a `tmpfs` of 10 MB, which is gone with the container.

| You have | Use |
|---|---|
| data that must survive | a named volume |
| configuration from the server | a bind mount with `:ro,Z` |
| temporary files, secrets | `--tmpfs` |
| logs | nothing: the container's output (Module 12) |

## Break-fix challenge (15 minutes)

A colleague wrote a start script for the database. The database doesn't start, and once it starts, the bank's data is missing:

```bash
cat broken/run-db.sh
./broken/run-db.sh
./check.sh
```

There are **three** faults. The bank's data isn't lost: don't delete any volume. Done when `./check.sh` reports no open points.

<details>
<summary>Solution</summary>

1. **`Permission denied` on `/docker-entrypoint-initdb.d`:** the bind mount has no `Z`.
2. **`/var/lib/postgres/data` instead of `/var/lib/postgresql/data`:** nobody complains about a folder that PostgreSQL never uses. Its files go into a nameless volume, as in 1.1, and it looks fine until the next container.
3. **`bank_data` instead of `bank-data`:** Podman doesn't complain about an unknown volume. It creates an empty one.

```bash
sed -i 's/initdb.d:ro /initdb.d:ro,Z /' broken/run-db.sh
./broken/run-db.sh; ./check.sh
sed -i 's#/var/lib/postgres/data#/var/lib/postgresql/data#' broken/run-db.sh
./broken/run-db.sh; ./check.sh
sed -i 's/bank_data/bank-data/' broken/run-db.sh
./broken/run-db.sh; ./check.sh
```

</details>

## Clean up

```bash
podman rm -f -t 10 db
podman volume rm bank-data bank_data
podman network rm bank
podman volume ls -q | grep -cE '^[0-9a-f]{64}$'
podman volume prune -f > /dev/null
podman volume ls -q
```

**Expected:** some nameless volumes, the ones from 1.1 and from the broken script, and then only volumes with names. `podman volume prune` removes volumes **without a name** that no container uses. With `--all` it also takes unused ones **with** a name: never use that on a server with databases.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `ready: command not found` | a new terminal | paste the last two lines of "Before you start" |
| the database hangs in `ready` | it didn't start | `Ctrl`+`C`, then `podman logs db` |
| `volume is being used` | a container still has it | `podman ps -a`, remove that container first |
| `password authentication failed` | the volume was made with another password | the password counts only for an empty volume |

**Next:** Module 15. The application developers: "Starting five containers by hand in the right order is not a deployment."
