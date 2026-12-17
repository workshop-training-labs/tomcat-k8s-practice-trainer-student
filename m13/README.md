# M13 · Container networking

You give the portal and its database a network of their own, where they find each other by name, and where nobody else can reach the database.

> **Ticket LB-113** · from: Operations
>
> "The portal can't find the database after a restart, and we don't know why."
>
> **Done when:** the portal finds its database by name, also after the database got a new container (Exercise 2).

**Time:** about 70 minutes (Exercise 1: 20 min, Exercise 2: 15 min, Exercise 3: 15 min, Exercise 4: 5 min, break-fix: 15 min).

**You need:** `lab start m13` provides the portal image from Module 12 and the database password as a Podman secret. The database from Days 2 and 3 is stopped; its data stays.

## Before you start

```bash
lab update
lab start m13
cd ~/lab/work/m13
REG=localhost:5001
BB=docker.io/library/busybox
```

## Exercise 1: Two containers look for each other

**1.1 Without a network of their own.**

```bash
podman run -d --name one $BB sleep 1000 > /dev/null
podman run -d --name two $BB sleep 1000 > /dev/null
for c in one two; do echo "$c: $(podman exec $c hostname -i)"; done
podman exec one ping -c 1 two
```

**Expected:** the **same address** twice, `10.0.2.100`, and `ping: bad address 'two'`. Each container lives alone behind its own small router. It can call out, but it doesn't know its neighbours.

**1.2 With a network.**

```bash
podman rm -f -t 0 one two > /dev/null
podman network create bank
podman network inspect bank | jq -c '.[0] | {driver, dns_enabled, subnet: .subnets[0].subnet}'
podman run -d --name one --network bank $BB sleep 1000 > /dev/null
podman run -d --name two --network bank $BB sleep 1000 > /dev/null
for c in one two; do echo "$c: $(podman exec $c hostname -i)"; done
podman exec one nslookup two.dns.podman | grep -A1 '^Name'
```

**Expected:** `"dns_enabled":true`, two different addresses such as `10.89.1.2` and `10.89.1.3`, and the answer to "where is `two`?".

```
        network "bank"  10.89.1.0/24
  ┌───────────┬───────────────┬──────────┐
  │  one      │  two          │  DNS     │
  │  .2       │  .3           │  .1      │   "two" → 10.89.1.3
  └───────────┴───────────────┴──────────┘
```

Podman runs a small DNS server for every network that you create. The default network has none.

**1.3 What a new container does to the address.**

```bash
podman rm -f -t 0 two > /dev/null
podman run -d --name three --network bank $BB sleep 1000 > /dev/null
podman run -d --name two --network bank $BB sleep 1000 > /dev/null
podman exec two hostname -i
podman exec one nslookup two.dns.podman | grep -A1 '^Name'
podman rm -f -t 0 one two three > /dev/null
```

**Expected:** `two` has **another address**, and its name points to the new one.

**Why it matters:** this is Operations' ticket. Somebody wrote down the database's address. It was right until the next restart.

## Exercise 2: The portal and its database

**2.1 The database, without a door to the outside.**

```bash
podman run -d --name db --network bank -v ./init:/docker-entrypoint-initdb.d:ro,Z \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD \
  docker.io/library/postgres:16
until podman exec db pg_isready -q -h 127.0.0.1 -U portal; do sleep 0.5; done
podman exec db psql -U portal -tAc 'SELECT count(*) FROM accounts'
podman port db | wc -l
```

**Expected:** `3` accounts and `0` open ports. The folder `init` holds the script that creates the tables; the image runs it once, when the database is new. (`-v` is the subject of Module 14.)

**2.2 The portal, with a door.**

```bash
podman run -d --name portal --network bank --memory 512m -p 8091:8080 \
  -e PORTAL_ENV=production \
  -e PORTAL_DB_URL=jdbc:postgresql://db:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASSWORD \
  $REG/portal/portal:1.0
until curl -sf http://localhost:8091/portal/health/ready; do sleep 0.5; done
podman port portal
```

**Expected:** `ready`, and `8080/tcp -> 0.0.0.0:8091`. The database's address is now simply `db`. The special `pasta` option from Module 12 is gone.

| Who calls | Which address | Why |
|---|---|---|
| portal → database | `db:5432` | same network: name and the **container's** port |
| browser → portal | `localhost:8091` | from outside: the **published** port |
| browser → database | none | no port was published |

**2.3 A new database container.** This is what happened in the ticket:

```bash
address() { podman inspect -f '{{.NetworkSettings.Networks.bank.IPAddress}}' db; }
echo "before: $(address)"
podman rm -f -t 5 db > /dev/null
podman run -d --name visitor --network bank $BB sleep 1000 > /dev/null
podman run -d --name db --network bank -v ./init:/docker-entrypoint-initdb.d:ro,Z \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD \
  docker.io/library/postgres:16 > /dev/null
echo "after: $(address)"
until curl -sf http://localhost:8091/portal/health/ready; do sleep 0.5; done
podman rm -f -t 0 visitor > /dev/null
```

**Expected:** two different addresses, and `ready` again, without touching the portal. It can take half a minute: Java remembers an address for 30 seconds before it asks again.

**The ticket is closed:** the portal asks for a name, and the network knows where it is today.

## Exercise 3: Who may talk to whom

**3.1 A network without a way out.** The database needs no internet, and a stolen database shouldn't have one:

```bash
podman network create --internal back
podman network create front
podman run --rm --network front $BB wget -q -T 5 -O /dev/null http://example.com; echo "front: $?"
podman run --rm --network back $BB wget -q -T 5 -O /dev/null http://example.com; echo "back: $?"
```

**Expected:** `front: 0`, and for `back` an error and `1`.

**3.2 Three containers, two networks.**

```
  browser ──► web (nginx) ──► portal ──► db
              └──── front ────┘   │
                                  └─ back ─┘
```

```bash
podman rm -f -t 5 portal db > /dev/null
podman run -d --name db --network back -v ./init:/docker-entrypoint-initdb.d:ro,Z \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD docker.io/library/postgres:16 > /dev/null
podman run -d --name portal --network back,front --memory 512m \
  -e PORTAL_DB_URL=jdbc:postgresql://db:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASSWORD $REG/portal/portal:1.0 > /dev/null
podman run -d --name web --network front -p 8088:8080 \
  -v ./front.conf:/etc/nginx/conf.d/default.conf:ro,Z docker.io/library/nginx:stable > /dev/null
until curl -sf http://localhost:8088/portal/health/ready; do sleep 0.5; done
podman exec web getent hosts portal > /dev/null && echo "web knows portal"
podman exec web getent hosts db > /dev/null || echo "web does not know db"
```

**Expected:** `ready`, `web knows portal`, `web does not know db`. Only the portal is in both networks. Whoever breaks into the web server still can't reach the database.

## Exercise 4: A pod

Containers in a **pod** share one network address. They reach each other with `localhost`:

```bash
podman pod create --name demo -p 8095:8080
podman run -d --pod demo --name demo-portal $REG/portal/portal:1.0 > /dev/null
until podman run --rm --pod demo $BB wget -qO- http://localhost:8080/portal/health/live; do sleep 0.5; done
podman pod rm -f -t 2 demo > /dev/null
```

**Expected:** `live`. A network is for containers that live separately; a pod is for helpers that belong to one application. You meet pods again on Day 5: in Kubernetes, every container is in one.

## Break-fix challenge (15 minutes)

Operations shows you the script that runs after a restart of the server:

```bash
podman rm -f -t 0 web portal db > /dev/null 2>&1
cat broken/start.sh
./broken/start.sh
./check.sh
```

There are **three** faults, one behind the other. Done when `./check.sh` reports no open points.

<details>
<summary>Solution</summary>

1. **Nothing answers on port 8091:** `-p 8091:80` leads to port 80 of the container, and Tomcat listens on 8080.
2. **A fixed address, `10.89.99.7`:** it belonged to some earlier database. Use the name `db`.
3. **The name `db` is unknown:** the portal is in the network `front`, the database in `bank`. Names work only inside one network.

```bash
sed -i 's/8091:80 /8091:8080 /' broken/start.sh
./broken/start.sh; ./check.sh
sed -i 's/10.89.99.7/db/' broken/start.sh
./broken/start.sh; ./check.sh
sed -i 's/--name portal --network front/--name portal --network bank/' broken/start.sh
./broken/start.sh; ./check.sh
```

</details>

## Clean up

```bash
podman rm -f -t 5 portal db
podman network rm bank back front
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `network already exists` | it's there from an earlier try | `lab start m13` |
| `bad address` or `UnknownHostException` | the two containers aren't in the same network | `podman inspect -f '{{json .NetworkSettings.Networks}}' <name>` |
| `address already in use` | another container has the port | `podman ps`, then remove it or take another port |
| the portal is `not ready` for some seconds | the database is still creating its tables | wait; see `podman logs db` |

**Next:** Module 14. The DBA lead noticed something in 2.3: "If the database container goes, the data goes with it. Unacceptable."
